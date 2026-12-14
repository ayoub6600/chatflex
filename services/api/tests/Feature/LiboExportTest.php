<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;
use Tests\TestCase;

class LiboExportTest extends TestCase
{
    use LazilyRefreshDatabase;

    private string $out;

    protected function setUp(): void
    {
        parent::setUp();
        $this->out = storage_path('framework/testing/libo-'.uniqid());
    }

    protected function tearDown(): void
    {
        File::deleteDirectory($this->out);
        parent::tearDown();
    }

    private function seedTeachingData(): void
    {
        $owner = User::factory()->create(['name' => 'Owner', 'is_admin' => true]);
        $customer = User::factory()->create(['name' => 'سالم']);
        $now = now();
        DB::table('dialect_lessons')->insert([
            ['phrase' => 'برشا', 'guidance' => 'يعني واجد، كثير', 'active' => true, 'source' => 'owner', 'created_at' => $now, 'updated_at' => $now],
            ['phrase' => 'x', 'guidance' => 'ما تتكلمش في السياسة', 'active' => true, 'source' => 'rule', 'created_at' => $now, 'updated_at' => $now],
            ['phrase' => 'قديم', 'guidance' => 'محذوف', 'active' => false, 'source' => 'owner', 'created_at' => $now, 'updated_at' => $now],
            ['phrase' => 'أنا سالم نبي حويجة', 'guidance' => 'يعني يبي حاجة صغيرة', 'active' => true, 'source' => 'escalation', 'created_at' => $now, 'updated_at' => $now],
        ]);
        DB::table('owner_style_samples')->insert(['user_id' => $owner->id, 'text' => 'شن الجو اليوم يا راجل', 'mood' => 'neutral', 'active' => true, 'created_at' => $now, 'updated_at' => $now]);
        $live = fn ($userId, $turns) => DB::table('live_sessions')->insert(['user_id' => $userId, 'model' => 'gemini-live', 'voice' => 'Kore', 'status' => 'ended',
            'max_seconds' => 600, 'seconds' => 60, 'transcript' => json_encode($turns, JSON_UNESCAPED_UNICODE), 'created_at' => $now, 'updated_at' => $now]);
        $live($owner->id, [['role' => 'user', 'text' => 'شنو أحوالك اليوم يا ليبو'], ['role' => 'model', 'text' => 'GEMINI_REPLY']]);
        $live($customer->id, [['role' => 'user', 'text' => 'CUSTOMER_LIVE']]);
        DB::table('speech_pronunciations')->insert(['phrase' => 'توا', 'spoken' => 'تَوّا', 'active' => true, 'created_at' => $now, 'updated_at' => $now]);

        $conversation = DB::table('conversations')->insertGetId(['user_id' => $customer->id, 'title' => 't', 'created_at' => $now, 'updated_at' => $now]);
        $msg = fn ($role, $content) => DB::table('messages')->insertGetId(['conversation_id' => $conversation, 'role' => $role, 'content' => $content, 'created_at' => $now, 'updated_at' => $now]);
        $q1 = $msg('user', 'نبي تاكسي لسوق الجمعة، رقمي 0912345678');
        $a1 = $msg('assistant', 'باهي، توا نشوفلك');
        $q2 = $msg('user', 'شن معنى زردة؟');
        $a2 = $msg('assistant', 'ما فهمتش');
        $fix = $msg('assistant', 'الزردة هي طلعة ولمة أكل مع الجماعة');
        $escalation = DB::table('ai_escalations')->insertGetId(['conversation_id' => $conversation, 'user_message_id' => $q2, 'assistant_message_id' => $a2,
            'question' => 'شن معنى زردة؟', 'status' => 'answered', 'owner_answer' => 'طلعة', 'reply_message_id' => $fix, 'created_at' => $now, 'updated_at' => $now]);
        DB::table('message_feedback')->insert([
            ['message_id' => $a1, 'user_id' => $customer->id, 'rating' => 1, 'escalation_id' => null, 'review_status' => 'approved', 'created_at' => $now, 'updated_at' => $now],
            ['message_id' => $a2, 'user_id' => $customer->id, 'rating' => -1, 'escalation_id' => $escalation, 'review_status' => 'approved', 'created_at' => $now, 'updated_at' => $now],
        ]);
        // A 👍 the owner has not reviewed yet is never exported.
        $q3 = $msg('user', 'UNREVIEWED_Q');
        $a3 = $msg('assistant', 'UNREVIEWED_A');
        DB::table('message_feedback')->insert(['message_id' => $a3, 'user_id' => $customer->id, 'rating' => 1, 'created_at' => $now, 'updated_at' => $now]);
    }

    /** @return list<array<string, mixed>> */
    private function read(string $file): array
    {
        $text = trim(File::get($this->out.'/'.$file.'.jsonl'));

        return $text === '' ? [] : array_map(fn ($line) => json_decode($line, true), explode("\n", $text));
    }

    public function test_default_export_holds_owner_data_only(): void
    {
        $this->seedTeachingData();
        $this->artisan('libo:export', ['--out' => $this->out])->assertSuccessful();

        $this->assertSame([['phrase' => 'برشا', 'meaning' => 'يعني واجد، كثير', 'source' => 'lesson:owner']], $this->read('lexicon'));
        $this->assertSame([['rule' => 'ما تتكلمش في السياسة']], $this->read('rules'));
        $this->assertSame([['text' => 'شن الجو اليوم يا راجل', 'mood' => 'neutral'], ['text' => 'شنو أحوالك اليوم يا ليبو', 'mood' => 'spoken']], $this->read('style'));
        $this->assertStringNotContainsString('GEMINI_REPLY', File::get($this->out.'/style.jsonl'));
        $this->assertStringNotContainsString('CUSTOMER_LIVE', File::get($this->out.'/style.jsonl'));
        $this->assertSame([['phrase' => 'توا', 'spoken' => 'تَوّا']], $this->read('pronunciations'));
        $sft = $this->read('sft');
        $this->assertCount(1, $sft);
        $this->assertSame('يعني واجد، كثير', $sft[0]['messages'][2]['content']);
        $this->assertSame([], $this->read('preference'));
        $this->assertStringNotContainsString('0912345678', File::get($this->out.'/sft.jsonl'));
        $this->assertFalse(json_decode(File::get($this->out.'/stats.json'), true)['with_customer_text']);
    }

    public function test_customer_text_is_opt_in_and_scrubbed(): void
    {
        $this->seedTeachingData();
        $this->artisan('libo:export', ['--out' => $this->out, '--with-customer-text' => true])->assertSuccessful();

        $all = implode('', array_map(fn ($f) => File::get($this->out.'/'.$f.'.jsonl'), ['sft', 'preference', 'lexicon']));
        $this->assertStringNotContainsString('0912345678', $all);
        $this->assertStringNotContainsString('سالم', $all);

        $sources = array_column($this->read('sft'), 'source');
        sort($sources);
        $this->assertSame(['lesson:escalation', 'lesson:owner', 'thumbs_down_fixed', 'thumbs_up'], $sources);
        $this->assertStringNotContainsString('UNREVIEWED', $all);
        $up = collect($this->read('sft'))->firstWhere('source', 'thumbs_up');
        $this->assertSame('نبي تاكسي لسوق الجمعة، رقمي [رقم_هاتف]', $up['messages'][1]['content']);
        $this->assertSame([['prompt' => 'شن معنى زردة؟', 'chosen' => 'الزردة هي طلعة ولمة أكل مع الجماعة', 'rejected' => 'ما فهمتش', 'source' => 'thumbs_down_fixed']], $this->read('preference'));
        $this->assertSame('أنا [اسم] نبي حويجة', collect($this->read('lexicon'))->firstWhere('source', 'lesson:escalation')['phrase']);
    }

    public function test_it_never_writes_to_the_database(): void
    {
        $this->seedTeachingData();
        $before = DB::table('dialect_lessons')->count() + DB::table('messages')->count();
        $this->artisan('libo:export', ['--out' => $this->out, '--with-customer-text' => true])->assertSuccessful();
        $this->assertSame($before, DB::table('dialect_lessons')->count() + DB::table('messages')->count());
    }
}
