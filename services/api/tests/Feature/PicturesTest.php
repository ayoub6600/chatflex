<?php

namespace Tests\Feature;

use App\Domains\Ai\Search\ImageMaker;
use App\Domains\Billing\Wallet;
use App\Models\Message;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Sleep;
use Illuminate\Support\Str;
use Tests\TestCase;

class PicturesTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

    /** @param  string|list<string>  $answer  the assistant's replies, in order */
    private function chat(string|array $answer, ?string $token = null): array
    {
        $sequence = Http::sequence();
        foreach ((array) $answer as $text) {
            $sequence->push(['choices' => [['message' => ['content' => $text]]]]);
        }
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake([
            'openrouter.ai/*' => $sequence,
            'api.openverse.org/*' => Http::response(['results' => [['title' => 'Phone', 'thumbnail' => 'https://api.openverse.org/thumb/'.md5((string) microtime(true)).'.jpg']]]),
            'image.pollinations.ai/*' => Http::response(base64_decode(self::PNG), 200, ['Content-Type' => 'image/png']),
        ]);
        $token ??= User::factory()->create(['name' => 'Ayoub Belhaj'])->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'x', 'request_key' => (string) Str::uuid()])->json('data.id');
        $reply = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'وريني آيفون 17 وقارنه', 'request_key' => (string) Str::uuid(),
        ])->assertCreated()->json('data.1');

        return [$token, $id, $reply];
    }

    public function test_compare_shows_two_pictures_and_prices_from_listed_libyan_shops(): void
    {
        $listed = User::factory()->create();
        $hidden = User::factory()->create();
        DB::table('shop_profiles')->insert([
            ['user_id' => $listed->id, 'name' => 'محل الأمل', 'address' => 'طرابلس، قرجي', 'listed' => true, 'created_at' => now(), 'updated_at' => now()],
            ['user_id' => $hidden->id, 'name' => 'محل خاص', 'address' => null, 'listed' => false, 'created_at' => now(), 'updated_at' => now()],
        ]);
        DB::table('shop_items')->insert([
            ['user_id' => $listed->id, 'kind' => 'product', 'title' => 'آيفون 17 برو', 'price_dirhams' => 7500000, 'available' => true, 'created_at' => now(), 'updated_at' => now()],
            ['user_id' => $hidden->id, 'kind' => 'product', 'title' => 'آيفون 17', 'price_dirhams' => 1000, 'available' => true, 'created_at' => now(), 'updated_at' => now()],
        ]);

        [, , $reply] = $this->chat("• الشاشة: 6.3 مقابل 6.2\n[[SHOW]] iPhone 17\n[[SHOW]] Samsung S26");

        $this->assertStringContainsString("🛍️ في محلات ليبيا:\n• آيفون 17 برو — 7500 د.ل · محل الأمل (طرابلس، قرجي)", $reply['content']);
        $this->assertStringNotContainsString('محل خاص', $reply['content']);
        $this->assertSame(2, preg_match_all('/!\[Phone\]\(https:\/\/api\.openverse\.org\//u', $reply['content']));
    }

    public function test_edit_redraws_with_the_last_seed_and_ads_keep_their_arabic_words(): void
    {
        Storage::fake('local');
        [$token, $id, $first] = $this->chat(["هيا\n[[DRAW]] a red car", "تمام\n[[EDIT]] a red car at night",
            "جاهز\n[[AD]] story | تخفيضات الجمعة | 20% على كل شي | sneakers on orange background"]);
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$first['id']}/draw")->assertOk();
        preg_match('/\[\[DREW:(\d+):/', (string) DB::table('messages')->where('id', $first['id'])->value('content'), $seed);

        $edit = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'خليها في الليل', 'request_key' => (string) Str::uuid()])->json('data.1');
        preg_match(ImageMaker::PENDING, $edit['content'], $match);
        $this->assertSame((int) $seed[1], ImageMaker::decode($match[1])['seed']);

        $ad = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'صمملي ستوري', 'request_key' => (string) Str::uuid()])->json('data.1');
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$ad['id']}/draw")->json('data.content');
        $this->assertStringContainsString('![AD::تخفيضات الجمعة::20% على كل شي](', $content);
        Http::assertSent(fn (ClientRequest $request) => str_contains($request->url(), 'width=576') && str_contains($request->url(), 'no%20text'));
    }

    public function test_four_options_without_a_key_draw_one_and_say_why(): void
    {
        Storage::fake('local');
        [$token, $id, $reply] = $this->chat(["هيا\n[[DRAW4]] a cat", "هيا\n[[DRAW4]] a dog"]);
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->json('data.content');
        $this->assertSame(1, substr_count($content, '![صورة من ChatFlex]'));
        $this->assertStringContainsString('الأربع اختيارات', $content);

        config(['chatflex.images.pollinations_key' => 'pk']);
        $reply = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'كلب', 'request_key' => (string) Str::uuid()])->json('data.1');
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->json('data.content');
        $this->assertSame(4, substr_count($content, '![صورة من ChatFlex]'));
    }

    public function test_album_lists_my_pictures_only(): void
    {
        [$token, $id] = $this->chat('مرحبا');
        DB::table('messages')->insert(['conversation_id' => $id, 'role' => 'assistant', 'content' => "هذي\n\n![Cat](https://x.example/cat.jpg)", 'created_at' => now(), 'updated_at' => now()]);
        $this->withToken($token)->getJson('/api/v1/album')->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.url', 'https://x.example/cat.jpg');
        $other = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->app['auth']->forgetGuards();
        $this->withToken($other)->getJson('/api/v1/album')->assertOk()->assertJsonCount(0, 'data');
    }

    public function test_snake_board_keeps_the_weekly_best_and_rewards_the_champion(): void
    {
        $winner = User::factory()->create(['name' => 'Ayoub Belhaj']);
        $token = $winner->createToken('mobile')->plainTextToken;
        $this->withToken($token)->postJson('/api/v1/games/snake', ['score' => 12])->assertOk();
        $this->withToken($token)->postJson('/api/v1/games/snake', ['score' => 7])->assertOk()
            ->assertJsonPath('data.mine', ['rank' => 1, 'score' => 12])->assertJsonPath('data.top.0.name', 'Ayoub B.');
        $this->withToken($token)->postJson('/api/v1/games/snake', ['score' => 999])->assertUnprocessable();

        $this->travel(7)->days();
        $this->artisan('games:snake-reward')->assertSuccessful();
        $this->artisan('games:snake-reward')->assertSuccessful();
        $this->assertSame(50, (int) DB::table('users')->where('id', $winner->id)->value('bonus_messages'));
    }

    public function test_pictures_come_from_the_free_ones_then_the_plan(): void
    {
        Storage::fake('local');
        config(['chatflex.images.daily_per_user' => 1]);
        [$token, $id, $first] = $this->chat(["هيا\n[[DRAW]] a cat", "هيا\n[[DRAW]] a dog", "هيا\n[[DRAW]] a cow"]);
        $userId = (int) DB::table('conversations')->where('id', $id)->value('user_id');
        $planId = DB::table('plans')->insertGetId(['code' => 'pics', 'name_ar' => 'ب', 'name_en' => 'P', 'price_minor' => 1, 'currency' => 'LYD',
            'period_days' => 30, 'message_units' => 100, 'image_count' => 1, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::transaction(fn () => app(Wallet::class)->grant($userId, DB::table('plans')->find($planId), 'card', null, null));

        $draw = function (array $reply) use ($token, $id) {
            return $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->json('data.content');
        };
        $send = fn () => $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'ارسم', 'request_key' => (string) Str::uuid()])->json('data.1');

        $this->assertStringContainsString('![صورة من ChatFlex]', $draw($first));
        $this->assertSame(1, (int) DB::table('subscriptions')->where('user_id', $userId)->value('images_remaining'));
        $this->assertStringContainsString('![صورة من ChatFlex]', $draw($send()));
        $this->assertSame(0, (int) DB::table('subscriptions')->where('user_id', $userId)->value('images_remaining'));
        $this->assertStringContainsString('خلصت صورك', $draw($send()));
        $this->withToken($token)->getJson('/api/v1/billing/wallet')->assertJsonPath('data.images_remaining', 0);
    }

    public function test_a_copied_picture_link_becomes_a_real_drawing_and_old_pictures_are_notes_in_the_history(): void
    {
        Storage::fake('local');
        [$token, $id, $first] = $this->chat(["هيا\n[[DRAW]] a tooth with a cavity",
            "فكرة حلوة، قاعد نرسمها توا.\n\n![صورة من ChatFlex](https://chatflex.aljidartech.com/api/v1/pictures/r4t8nvzq2m9kpx6cd1jhs7lw3uy0ebg5foit9da.jpg)\n[[DREW:123456:a cute delivery boy on a scooter]]"]);
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$first['id']}/draw")->assertOk();

        $second = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'اصنعلي صورة طفل توصيل', 'request_key' => (string) Str::uuid()])->json('data.1');

        $this->assertStringNotContainsString('r4t8nvzq', $second['content']);
        $this->assertSame(1, preg_match(ImageMaker::PENDING, $second['content'], $match));
        $this->assertSame('a cute delivery boy on a scooter', ImageMaker::decode($match[1])['p']);
        Http::assertSent(function (ClientRequest $request) {
            if (! str_contains($request->url(), 'openrouter.ai') || ! str_contains(json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'طفل توصيل')) {
                return false;
            }
            $history = json_encode(array_values(array_filter($request['messages'], fn ($m) => $m['role'] !== 'system')), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);

            return ! str_contains($history, '/api/v1/pictures/') && ! str_contains($history, '[[DREW:') && str_contains($history, '[ملاحظة: وصف الصورة اللي رسمتها قبل: a tooth with a cavity]');
        });
    }

    public function test_a_copied_history_note_becomes_a_real_drawing(): void
    {
        Storage::fake('local');
        [$token, $id, $first] = $this->chat(['(رسمت صورة: Waist-up portrait of a delivery rider in an orange jacket)',
            "تمام\n[ملاحظة: وصف الصورة اللي رسمتها قبل: a rider at night]"]);
        $this->assertSame(1, preg_match(ImageMaker::PENDING, $first['content'], $match));
        $this->assertSame('Waist-up portrait of a delivery rider in an orange jacket', ImageMaker::decode($match[1])['p']);
        $second = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'اي يلا اصنع', 'request_key' => (string) Str::uuid()])->json('data.1');
        $this->assertSame(1, preg_match(ImageMaker::PENDING, $second['content'], $match));
        $this->assertSame('a rider at night', ImageMaker::decode($match[1])['p']);
        $this->assertStringStartsWith('تمام', $second['content']);
    }

    public function test_same_man_from_his_photo_redraws_that_photo_and_never_shows_the_prompt(): void
    {
        Storage::fake('local');
        $note = '(رسمت صورة: Waist-up vertical portrait of the exact same man from the reference photo, professional studio-quality result. '
            .str_repeat('Keep his entire head and face 100% identical to the reference, change ONLY the background and clothes: a white dentist lab coat. ', 6).'elegant composition)';
        [$token, $id] = $this->chat(['أهلا', "باهي يا أيوب، هاني نعاودها توا 👌\n\n".$note]);
        $photo = 'chat-images/'.$id.'/1-abc.png';
        Storage::disk('local')->put($photo, base64_decode(self::PNG));
        (new Message)->forceFill(['conversation_id' => $id, 'role' => 'user', 'content' => 'هذي صورتي', 'image_path' => $photo])->save();

        $reply = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'عاودها', 'request_key' => (string) Str::uuid()])->json('data.1');
        $this->assertStringNotContainsString('Waist-up', preg_replace(ImageMaker::PENDING, '', $reply['content']));
        $this->assertStringNotContainsString('رسمت صورة', $reply['content']);
        $this->assertSame(1, preg_match(ImageMaker::PENDING, $reply['content'], $match));
        $job = ImageMaker::decode($match[1]);
        $this->assertStringStartsWith('Waist-up vertical portrait of the exact same man', $job['p']);
        $this->assertStringContainsString('elegant composition', $job['p']);
        $this->assertTrue(Storage::disk('local')->exists('generated/'.$job['src']));

        config(['chatflex.images.nano_libo.url' => 'https://libo.example/draw', 'chatflex.images.nano_libo.key' => 'nk']);
        Http::fake(['libo.example/*' => Http::response(base64_decode(self::PNG), 200, ['Content-Type' => 'image/jpeg'])]);
        $drawn = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->assertOk()->json();
        $this->assertStringContainsString('/api/v1/pictures/', json_encode($drawn, JSON_UNESCAPED_SLASHES));
        Http::assertSent(fn (ClientRequest $r) => $r->url() === 'https://libo.example/draw' && is_string($r['image'] ?? null) && $r['image'] !== '');
    }

    public function test_the_customers_words_keep_his_photo_and_a_sleeping_nano_libo_is_waited_for_not_replaced_by_a_stranger(): void
    {
        Storage::fake('local');
        Sleep::fake();
        [$token, $id] = $this->chat(['أهلا',
            "باهي، نخليه نفس الراجل بالضبط 👌\n[[DRAW]] A close-up portrait of the same elderly man with white hair, now wearing a white dentist coat in a dental clinic",
            "تمام 👌\n[[DRAW]] An old man in a white dentist coat in a dental clinic"]);
        $photo = 'chat-images/'.$id.'/1-abc.png';
        Storage::disk('local')->put($photo, base64_decode(self::PNG));
        (new Message)->forceFill(['conversation_id' => $id, 'role' => 'user', 'content' => 'شن هذا؟', 'image_path' => $photo])->save();

        // The model's own words point back at the man.
        $first = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'خليه بالبالطو', 'request_key' => (string) Str::uuid()])->json('data.1');
        $this->assertSame(1, preg_match(ImageMaker::PENDING, $first['content'], $match));
        $this->assertArrayHasKey('src', ImageMaker::decode($match[1]));
        // Only the customer's words do («نفس الراجل»), the model forgot to say so.
        $second = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'خليه نفس الراجل بالضبط بس لابس بالطو دكتور أسنان أبيض وفي عيادة أسنان', 'request_key' => (string) Str::uuid(),
        ])->json('data.1');
        $this->assertSame(1, preg_match(ImageMaker::PENDING, $second['content'], $match));
        $this->assertArrayHasKey('src', ImageMaker::decode($match[1]));

        // Nano Libo is asleep twice, then awake; free Pollinations (which ignores the photo) is never asked.
        config(['chatflex.images.nano_libo.url' => 'https://libo.example/draw', 'chatflex.images.nano_libo.key' => 'nk', 'chatflex.images.pollinations_key' => '']);
        Http::fake(['libo.example/*' => Http::sequence()->push('waking', 503)->push('waking', 503)
            ->push(base64_decode(self::PNG), 200, ['Content-Type' => 'image/jpeg'])]);
        $drawn = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$second['id']}/draw")->assertOk()->json();
        $this->assertStringContainsString('/api/v1/pictures/', json_encode($drawn, JSON_UNESCAPED_SLASHES));
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), 'pollinations'));
        Http::assertSentCount(3);
    }

    public function test_arabic_sign_words_go_over_the_picture_and_nothing_is_added_to_his_face(): void
    {
        Storage::fake('local');
        [$token, $id] = $this->chat(['أهلا',
            "توا 👌\n[[DRAW]] the same man, wearing glasses if present, in a white dentist coat in a clinic with a sign on the wall | مصحة التوفيق | الدكتور عثمان القلال"]);
        $photo = 'chat-images/'.$id.'/1-abc.png';
        Storage::disk('local')->put($photo, base64_decode(self::PNG));
        (new Message)->forceFill(['conversation_id' => $id, 'role' => 'user', 'content' => 'صورتي', 'image_path' => $photo])->save();
        $reply = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'خليني دكتور أسنان', 'request_key' => (string) Str::uuid()])->json('data.1');
        $this->assertSame(1, preg_match(ImageMaker::PENDING, $reply['content'], $match));
        $job = ImageMaker::decode($match[1]);
        $this->assertSame(['h' => 'مصحة التوفيق', 's' => 'الدكتور عثمان القلال'], $job['ad']);
        $this->assertStringNotContainsString('مصحة', $job['p']);
        $this->assertStringNotContainsString('glasses if present', $job['p']);
        $this->assertStringContainsString('no letters', $job['p']);
        $this->assertStringContainsString('Do not add glasses', $job['p']);
        $this->assertArrayHasKey('src', $job);
    }

    public function test_asking_to_change_an_attached_photo_edits_that_photo(): void
    {
        Storage::fake('local');
        $maker = app(ImageMaker::class);
        $src = function (string $asked, bool $attached, string $marker = '[[DRAW]]') use ($maker): bool {
            $reply = $maker->extract("توا\n{$marker} a blue teapot on a table", 1, fn () => 'photo.png', $asked, $attached);
            $this->assertSame(1, preg_match(ImageMaker::PENDING, $reply, $match), $asked);

            return isset(ImageMaker::decode($match[1])['src']);
        };
        foreach (['عدّل الصورة هذي: خلي لون البراد أزرق', 'عدل الصورة', 'خلّي لونه أزرق', 'غيّر الخلفية', 'شيل الكاس وبدّل اللون'] as $asked) {
            $this->assertTrue($src($asked, true), $asked);
            $this->assertFalse($src($asked, false), $asked);
        }
        foreach (['ارسملي زي هذي وخليها أزرق', 'نبي بدلة زي هذي', 'شن معدل البيع؟'] as $asked) {
            $this->assertFalse($src($asked, true), $asked);
        }
        $this->assertTrue($src('أزرق أحسن', true, '[[EDIT]]'));
    }
}
