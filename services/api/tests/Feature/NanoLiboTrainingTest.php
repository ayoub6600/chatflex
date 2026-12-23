<?php

namespace Tests\Feature;

use App\Domains\Ai\Search\ImageMaker;
use App\Domains\Identity\AccountDeletion;
use App\Domains\NanoLibo\BlindEval;
use App\Domains\NanoLibo\DatasetExport;
use App\Domains\NanoLibo\FalLora;
use App\Domains\NanoLibo\LoraTrainer;
use App\Domains\NanoLibo\LoraVersions;
use App\Domains\NanoLibo\TrainingSamples;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;
use ZipArchive;

class NanoLiboTrainingTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const HF_TOKEN = 'hf_secret_token_abc';

    private const FAL_KEY = 'fal-secret-key-xyz';

    private const TRAIN_TOKEN = 'train-token-0123456789abcdef0123456789abcdef';

    private const KAGGLE_KEY = 'kaggle-secret-key-777';

    private int $pictures = 0;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
        config([
            'chatflex.images.nano_libo.url' => '', 'chatflex.images.gemini' => false, 'chatflex.images.pollinations_key' => '',
            'chatflex.images.cloudflare.token' => '',
            'chatflex.images.nano_libo.hf_repo' => 'aljidar/nano-libo', 'chatflex.images.nano_libo.hf_token' => self::HF_TOKEN,
            'chatflex.images.nano_libo.fal.key' => self::FAL_KEY, 'chatflex.images.nano_libo.fal.daily_usd' => 0.5,
            'chatflex.images.nano_libo.training.token' => self::TRAIN_TOKEN,
            'chatflex.images.nano_libo.training.kaggle_username' => '', 'chatflex.images.nano_libo.training.kaggle_key' => '',
        ]);
    }

    /** A real little picture; each colour gives different bytes and a different fingerprint. */
    private static function picture(int $seed = 1): string
    {
        $image = imagecreatetruecolor(32, 32);
        mt_srand($seed);
        for ($i = 0; $i < 40; $i++) {
            imagefilledrectangle($image, mt_rand(0, 31), mt_rand(0, 31), mt_rand(0, 31), mt_rand(0, 31), imagecolorallocate($image, mt_rand(0, 255), mt_rand(0, 255), mt_rand(0, 255)));
        }
        ob_start();
        imagepng($image);

        return (string) ob_get_clean();
    }

    private function agreed(): User
    {
        $user = User::factory()->create(['name' => 'Salem Elmabrouk']);
        app(TrainingSamples::class)->agree($user);

        return $user->refresh();
    }

    /** @param  array<string, mixed>  $job */
    private function collect(User $user, array $job = [], int $seed = 1, string $provider = 'cloudflare', ?int $messageId = null): int
    {
        $name = ImageMaker::keep(self::picture($seed), 'png');

        return app(TrainingSamples::class)->collect($user, $job + ['p' => 'a bowl of bazin with red sauce', 'n' => 1], [$name => $provider], $messageId);
    }

    private function owner(): User
    {
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');

        return $owner;
    }

    private function version(int $number, string $status = 'candidate'): int
    {
        return DB::table('nano_libo_versions')->insertGetId([
            'number' => $number, 'name' => 'nano-libo-v'.$number, 'hf_repo' => 'aljidar/nano-libo', 'hf_file' => LoraVersions::fileName($number),
            'status' => $status, 'created_at' => now(), 'updated_at' => now(),
        ]);
    }

    /** @return array<string, mixed> */
    private static function fal(): array
    {
        return [
            'huggingface.co/*' => Http::response(str_repeat('L', 4096)),
            'rest.fal.ai/storage/upload/initiate*' => Http::response(['upload_url' => 'https://upload.fal.test/put/abc', 'file_url' => 'https://v3b.fal.media/files/b/store/lora-link.safetensors']),
            'upload.fal.test/*' => Http::response('', 200),
            'fal.run/*' => Http::response(['images' => [['url' => 'data:image/png;base64,'.base64_encode(self::picture(9))]], 'has_nsfw_concepts' => [false]]),
        ];
    }

    // ---- consent ----

    public function test_learning_from_my_pictures_is_off_until_the_customer_says_yes(): void
    {
        $user = User::factory()->create();
        Sanctum::actingAs($user);

        $this->getJson('/api/v1/nano-libo/consent')->assertOk()->assertJsonPath('data.enabled', false);
        $this->assertSame(0, $this->collect($user));
        // A bare «on» is not enough: the customer agrees and says they are 18 or older.
        $this->patchJson('/api/v1/nano-libo/consent', ['enabled' => true])->assertUnprocessable();
        $this->patchJson('/api/v1/nano-libo/consent', ['enabled' => true, 'agreed' => true, 'adult' => false])->assertUnprocessable();
        $this->assertNull($user->refresh()->train_consent_at);

        $this->patchJson('/api/v1/nano-libo/consent', ['enabled' => true, 'agreed' => true, 'adult' => true])->assertOk()->assertJsonPath('data.enabled', true);
        $this->assertNotNull($user->refresh()->train_consent_at);
        $this->assertSame(1, $this->collect($user));
        $this->getJson('/api/v1/nano-libo/consent')->assertJsonPath('data.pictures', 1);
    }

    public function test_a_visitor_has_no_way_in(): void
    {
        $this->getJson('/api/v1/nano-libo/consent')->assertUnauthorized();
        $this->patchJson('/api/v1/nano-libo/consent', ['enabled' => true, 'agreed' => true, 'adult' => true])->assertUnauthorized();
        $this->assertSame(0, app(TrainingSamples::class)->collect(null, ['p' => 'a cat'], [ImageMaker::keep(self::picture(), 'png') => 'cloudflare']));
    }

    public function test_taking_the_agreement_back_deletes_every_picture(): void
    {
        $user = $this->agreed();
        $other = $this->agreed();
        $this->collect($user, [], 1);
        $this->collect($user, [], 2);
        $this->collect($other, [], 3);
        DB::table('nano_libo_samples')->where('user_id', $user->id)->limit(1)->update(['status' => 'approved']);
        $paths = DB::table('nano_libo_samples')->where('user_id', $user->id)->pluck('path')->all();
        Sanctum::actingAs($user);

        $this->patchJson('/api/v1/nano-libo/consent', ['enabled' => false])->assertOk()->assertJsonPath('data.enabled', false)->assertJsonPath('data.deleted', 2);

        $this->assertNull($user->refresh()->train_consent_at);
        $this->assertSame(0, DB::table('nano_libo_samples')->where('user_id', $user->id)->count());
        foreach ($paths as $path) {
            Storage::disk('local')->assertMissing($path);
        }
        $this->assertSame(1, DB::table('nano_libo_samples')->where('user_id', $other->id)->count());
        $this->assertSame(0, $this->collect($user, [], 4));
    }

    // ---- what is never kept ----

    public function test_personal_photos_real_people_minors_and_unsafe_prompts_are_never_kept(): void
    {
        $user = $this->agreed();
        $samples = app(TrainingSamples::class);

        $this->assertSame('personal_photo', $samples->whyNot($user, ['p' => 'Redraw this exact person as a cartoon', 'src' => 'abc.jpg']));
        $this->assertSame('personal_photo', $samples->whyNot($user, ['p' => 'a cat', 'act' => 'bg']));
        $this->assertSame('real_person', $samples->whyNot($user, ['p' => 'the same man from the reference photo, in a suit']));
        $this->assertSame('real_person', $samples->whyNot($user, ['p' => 'portrait of my daughter at the beach']));
        $this->assertSame('not_a_picture', $samples->whyNot($user, ['p' => 'shop background', 'ad' => ['h' => 'تخفيضات', 's' => '']]));
        $this->assertNull($samples->whyNot($user, ['p' => 'old Tripoli medina alley with blue doors']));
        $this->assertSame(0, $this->collect($user, ['src' => 'abc.jpg']));
        // Nano Banana's pictures are not ours to train on.
        $this->assertSame(0, $this->collect($user, [], 5, 'gemini'));

        $pupil = $this->agreed();
        DB::table('study_notes')->insert(['user_id' => $pupil->id, 'subject' => 'math', 'grade' => 'prep', 'title' => 't', 'source_text' => 's', 'summary' => '[]', 'created_at' => now(), 'updated_at' => now()]);
        $this->assertSame('minor', $samples->whyNot($pupil, ['p' => 'a cat']));
        $this->assertSame(0, $this->collect($pupil, [], 6));

        $suspended = $this->agreed();
        $suspended->forceFill(['suspended_at' => now()])->save();
        $this->assertSame('suspended', $samples->whyNot($suspended, ['p' => 'a cat']));
    }

    public function test_a_pupil_cannot_turn_it_on(): void
    {
        $pupil = User::factory()->create();
        DB::table('study_quizzes')->insert(['user_id' => $pupil->id, 'subject' => 'math', 'grade' => 'sec1'] + $this->quizDefaults());
        Sanctum::actingAs($pupil);

        $this->patchJson('/api/v1/nano-libo/consent', ['enabled' => true, 'agreed' => true, 'adult' => true])->assertForbidden();
        $this->assertNull($pupil->refresh()->train_consent_at);
    }

    /** @return array<string, mixed> */
    private function quizDefaults(): array
    {
        $defaults = ['created_at' => now(), 'updated_at' => now()];
        foreach (DB::getSchemaBuilder()->getColumns('study_quizzes') as $column) {
            if (! $column['nullable'] && $column['default'] === null && ! in_array($column['name'], ['id', 'user_id', 'subject', 'grade', 'created_at', 'updated_at'], true)) {
                $defaults[$column['name']] = str_contains($column['type_name'], 'int') ? 0 : (str_contains($column['type_name'], 'json') || $column['type_name'] === 'text' ? '[]' : 'x');
            }
        }

        return $defaults;
    }

    public function test_captions_lose_names_phones_and_emails(): void
    {
        $user = $this->agreed();
        $this->collect($user, ['p' => 'a birthday cake for Salem Elmabrouk, call 0912345678 or salem@example.com, see https://example.com/x, warm light']);

        $caption = (string) DB::table('nano_libo_samples')->value('caption');
        foreach (['Salem', 'Elmabrouk', '0912345678', 'salem@example.com', 'example.com', '['] as $leak) {
            $this->assertStringNotContainsString($leak, $caption);
        }
        $this->assertStringContainsString('a birthday cake', $caption);
        $this->assertStringContainsString('warm light', $caption);
    }

    public function test_a_thumbs_down_a_report_or_a_refused_picture_takes_the_picture_out(): void
    {
        $user = $this->agreed();
        $conversation = DB::table('conversations')->insertGetId(['user_id' => $user->id, 'created_at' => now(), 'updated_at' => now()] + $this->conversationDefaults());
        $message = fn () => DB::table('messages')->insertGetId(['conversation_id' => $conversation, 'role' => 'assistant', 'content' => 'x', 'created_at' => now(), 'updated_at' => now()]);
        [$disliked, $reported, $fine] = [$message(), $message(), $message()];
        $this->collect($user, [], 1, 'cloudflare', $disliked);
        $this->collect($user, [], 2, 'cloudflare', $reported);
        $this->collect($user, [], 3, 'cloudflare', $fine);
        DB::table('nano_libo_samples')->update(['status' => 'approved']);
        DB::table('message_feedback')->insert(['message_id' => $disliked, 'user_id' => $user->id, 'rating' => -1, 'created_at' => now(), 'updated_at' => now()]);
        DB::table('content_reports')->insert(['reporter_id' => $user->id, 'kind' => 'message', 'message_id' => $reported, 'reason' => 'sexual', 'status' => 'open', 'created_at' => now(), 'updated_at' => now()]);
        $gone = DB::table('nano_libo_samples')->whereIn('message_id', [$disliked, $reported])->pluck('path')->all();

        $this->assertSame(2, app(TrainingSamples::class)->sweep());

        $this->assertSame(['disliked', 'reported'], DB::table('nano_libo_samples')->where('status', 'rejected')->orderBy('id')->pluck('reject_reason')->all());
        foreach ($gone as $path) {
            Storage::disk('local')->assertMissing($path);
        }
        $this->assertSame(1, app(DatasetExport::class)->build(Storage::disk('local')->path('out'))['count']);
    }

    /** @return array<string, mixed> */
    private function conversationDefaults(): array
    {
        $defaults = [];
        foreach (DB::getSchemaBuilder()->getColumns('conversations') as $column) {
            if (! $column['nullable'] && $column['default'] === null && ! in_array($column['name'], ['id', 'user_id', 'created_at', 'updated_at'], true)) {
                $defaults[$column['name']] = str_contains($column['type_name'], 'int') ? 0 : 'x';
            }
        }

        return $defaults;
    }

    public function test_a_picture_the_content_check_refused_is_never_kept(): void
    {
        // A refused picture is not stored at all, so ImageMaker has nothing to hand over.
        config(['chatflex.images.cloudflare.account_id' => 'acc', 'chatflex.images.cloudflare.token' => 'cf', 'chatflex.openai.api_key' => 'sk-test', 'chatflex.safety.moderation' => true]);
        Http::fake([
            'api.cloudflare.com/*' => Http::response(['result' => ['image' => base64_encode(self::picture())]]),
            'api.openai.com/*' => Http::response(['results' => [['flagged' => true, 'categories' => ['violence/graphic' => true]]]]),
            '*' => Http::response('', 500),
        ]);
        $maker = app(ImageMaker::class);

        $maker->finish(['p' => 'a cat', 'n' => 1, 'seed' => 1], 'https://x/pictures/', $this->agreed()->id);

        $this->assertSame([], $maker->drawn());
    }

    public function test_deleting_the_account_deletes_its_training_pictures(): void
    {
        $user = $this->agreed();
        $this->collect($user);
        $path = (string) DB::table('nano_libo_samples')->value('path');
        Storage::disk('local')->assertExists($path);

        app(AccountDeletion::class)->delete($user);

        Storage::disk('local')->assertMissing($path);
        $this->assertSame(0, DB::table('nano_libo_samples')->count());
    }

    // ---- review + export ----

    public function test_the_owner_reviews_pictures_without_seeing_whose_they_are(): void
    {
        $user = $this->agreed();
        $this->collect($user, [], 1);
        $this->collect($user, [], 2);
        [$first, $second] = DB::table('nano_libo_samples')->orderBy('id')->pluck('id')->all();
        $this->owner();

        $list = $this->getJson('/admin/api/console/nano-libo/samples')->assertOk()
            ->assertJsonPath('data.counts.pending', 2)->assertJsonPath('data.consenting_users', 1)->json('data.samples.0');
        $this->assertSame(['id', 'caption', 'provider', 'reject_reason', 'created_at'], array_keys($list));
        $this->get("/admin/api/console/nano-libo/samples/{$first}/picture")->assertOk();

        $this->postJson('/admin/api/console/nano-libo/samples/review', ['ids' => [$first], 'action' => 'approve'])->assertOk()->assertJsonPath('data.changed', 1);
        $this->postJson('/admin/api/console/nano-libo/samples/review', ['ids' => [$second], 'action' => 'reject', 'reason' => 'face'])->assertOk();

        $this->assertSame(['approved', 'rejected'], DB::table('nano_libo_samples')->orderBy('id')->pluck('status')->all());
        $this->assertSame('owner_face', DB::table('nano_libo_samples')->where('id', $second)->value('reject_reason'));
        $this->get("/admin/api/console/nano-libo/samples/{$second}/picture")->assertNotFound();
    }

    public function test_the_review_is_for_the_owner_only(): void
    {
        $this->getJson('/admin/api/console/nano-libo/samples')->assertUnauthorized();
        $this->actingAs(User::factory()->create(), 'web');
        $this->getJson('/admin/api/console/nano-libo/samples')->assertForbidden();
    }

    public function test_export_makes_a_zip_and_a_manifest_without_duplicates_or_unapproved_pictures(): void
    {
        $user = $this->agreed();
        $this->collect($user, ['p' => 'bazin on a plate'], 1);
        $this->collect($user, ['p' => 'red tea with foam'], 2);
        $this->collect($user, ['p' => 'still waiting for review'], 3);
        $this->assertSame(0, $this->collect($user, ['p' => 'the same bytes again'], 1));
        DB::table('nano_libo_samples')->where('caption', '!=', 'still waiting for review')->update(['status' => 'approved']);
        // The same picture saved again as JPEG: other bytes, same look.
        $again = imagecreatefromstring(self::picture(1));
        ob_start();
        imagejpeg($again, null, 95);
        $copy = TrainingSamples::FOLDER.'copy.jpg';
        Storage::disk('local')->put($copy, (string) ob_get_clean());
        DB::table('nano_libo_samples')->insert(['user_id' => $user->id, 'path' => $copy, 'sha256' => hash('sha256', 'copy'), 'caption' => 'a near copy', 'status' => 'approved', 'created_at' => now(), 'updated_at' => now()]);
        $out = Storage::disk('local')->path('export-test');

        $this->artisan('nano-libo:export-dataset', ['--out' => $out])->assertSuccessful();

        $manifest = json_decode((string) file_get_contents($out.'/manifest.json'), true);
        $this->assertSame(2, $manifest['count']);
        $this->assertSame(1, $manifest['skipped_duplicates_or_missing']);
        $this->assertSame(['bazin on a plate', 'red tea with foam'], array_column($manifest['files'], 'text'));
        $this->assertArrayNotHasKey('user_id', $manifest['files'][0]);
        $zip = new ZipArchive;
        $zip->open($out.'/dataset.zip');
        $this->assertSame(4, $zip->numFiles);
        $lines = array_filter(explode("\n", (string) $zip->getFromName('train/metadata.jsonl')));
        $this->assertCount(2, $lines);
        $first = json_decode($lines[0], true);
        $this->assertSame(['file_name', 'text'], array_keys($first));
        $this->assertNotFalse($zip->getFromName('train/'.$first['file_name']));
        $this->assertStringNotContainsString($user->email, (string) file_get_contents($out.'/manifest.json'));
    }

    // ---- training ----

    private function approvedSamples(int $count): void
    {
        $user = $this->agreed();
        for ($i = 1; $i <= $count; $i++) {
            $this->collect($user, ['p' => 'Libyan picture '.$i], 100 + (++$this->pictures));
        }
        DB::table('nano_libo_samples')->update(['status' => 'approved']);
    }

    public function test_training_waits_for_enough_new_pictures_and_enough_days(): void
    {
        config(['chatflex.images.nano_libo.training.min_new_samples' => 3, 'chatflex.images.nano_libo.training.min_days' => 14]);
        $this->approvedSamples(2);
        $trainer = app(LoraTrainer::class);

        $this->assertSame('not_due', $trainer->start()['reason']);

        $this->approvedSamples(1);
        $this->version(1, 'approved');
        $this->assertSame('not_due', $trainer->start()['reason']);
        $this->assertSame(0, DB::table('nano_libo_train_runs')->count());

        $this->travel(15)->days();
        $this->artisan('nano-libo:train')->assertSuccessful();

        $run = DB::table('nano_libo_train_runs')->first();
        $this->assertSame(['queued', 'auto', 2, 3, 'nano-libo-v1.safetensors'], [$run->status, $run->trigger, (int) $run->version_number, (int) $run->samples_count, $run->resume_file]);
        Storage::disk('local')->assertExists($run->dataset_path);
        $this->assertSame('already_running', $trainer->start(true)['reason']);
    }

    public function test_train_now_skips_the_wait_but_not_the_pictures(): void
    {
        $this->owner();
        $this->postJson('/admin/api/console/nano-libo/training/start')->assertUnprocessable()->assertJsonPath('data.reason', 'no_pictures');

        $this->approvedSamples(1);
        $this->postJson('/admin/api/console/nano-libo/training/start')->assertCreated()->assertJsonPath('data.samples', 1)->assertJsonPath('data.started_on_kaggle', false);
        $this->assertSame('manual', DB::table('nano_libo_train_runs')->value('trigger'));
        $this->getJson('/admin/api/console/nano-libo/training')->assertOk()->assertJsonPath('data.due.running', true)->assertJsonPath('data.runs.0.status', 'queued');
    }

    public function test_the_fal_trainer_is_off_and_says_why_when_turned_on(): void
    {
        $this->approvedSamples(1);
        config(['chatflex.images.nano_libo.training.fal_trainer' => true]);

        $this->assertSame('fal_trainer_unavailable', app(LoraTrainer::class)->start(true)['reason']);
    }

    public function test_the_notebook_gets_its_job_and_dataset_only_with_the_token(): void
    {
        $this->approvedSamples(2);
        $this->version(1, 'approved');
        app(LoraTrainer::class)->start(true);

        $this->getJson('/api/v1/nano-libo/training/job')->assertUnauthorized();
        $this->withToken('wrong')->getJson('/api/v1/nano-libo/training/job')->assertUnauthorized();
        $this->withToken('wrong')->get('/api/v1/nano-libo/training/dataset')->assertUnauthorized();

        $job = $this->withToken(self::TRAIN_TOKEN)->getJson('/api/v1/nano-libo/training/job')->assertOk()
            ->assertJsonPath('data.version', 2)->assertJsonPath('data.file', 'nano-libo-v2.safetensors')
            ->assertJsonPath('data.resume_file', 'nano-libo-v1.safetensors')->assertJsonPath('data.hf_repo', 'aljidar/nano-libo')->json('data');
        // The job tells the notebook what to do, and carries no key of any kind.
        $this->assertStringNotContainsString(self::HF_TOKEN, json_encode($job));
        $this->assertStringNotContainsString(self::TRAIN_TOKEN, json_encode($job));
        $this->withToken(self::TRAIN_TOKEN)->get('/api/v1/nano-libo/training/dataset')->assertOk()->assertHeader('content-type', 'application/zip');
        $this->withToken(self::TRAIN_TOKEN)->get('/api/v1/nano-libo/training/script')->assertOk()->assertSee('NANO_LIBO_TRAIN_TOKEN');
        $this->assertSame('running', DB::table('nano_libo_train_runs')->value('status'));

        config(['chatflex.images.nano_libo.training.token' => 'short']);
        $this->withToken('short')->getJson('/api/v1/nano-libo/training/job')->assertNotFound();
    }

    public function test_a_finished_run_becomes_a_candidate_only_when_the_file_is_in_the_private_repo(): void
    {
        $this->approvedSamples(2);
        $this->version(1, 'approved');
        $run = app(LoraTrainer::class)->start(true)['run'];
        Http::fake(['huggingface.co/*' => Http::sequence()->push('', 404)->push('', 302, ['Location' => 'https://cdn.example/x'])]);

        $this->withToken(self::TRAIN_TOKEN)->postJson('/api/v1/nano-libo/training/done', ['run' => $run, 'steps' => 1500])
            ->assertUnprocessable()->assertJsonPath('data.error', 'not_on_hugging_face');
        $this->assertSame(1, DB::table('nano_libo_versions')->count());

        $this->withToken(self::TRAIN_TOKEN)->postJson('/api/v1/nano-libo/training/done', ['run' => $run, 'steps' => 1500, 'sha256' => str_repeat('a', 64)])
            ->assertOk()->assertJsonPath('data.version', 2);

        Http::assertSent(fn (ClientRequest $request) => $request->method() === 'HEAD'
            && $request->url() === 'https://huggingface.co/aljidar/nano-libo/resolve/main/nano-libo-v2.safetensors' && $request->hasHeader('Authorization', 'Bearer '.self::HF_TOKEN));
        $version = DB::table('nano_libo_versions')->where('number', 2)->first();
        $this->assertSame(['candidate', 1, 2, 1500], [$version->status, (int) $version->parent_number, (int) $version->samples_count, (int) $version->steps]);
        $this->assertSame('approved', DB::table('nano_libo_versions')->where('number', 1)->value('status'));
        $this->assertSame('done', DB::table('nano_libo_train_runs')->value('status'));
        // Those pictures are no longer «new»: the next run waits for 200 others.
        $this->assertSame(0, DB::table('nano_libo_samples')->whereNull('version_id')->count());
        $this->assertSame(0, app(LoraTrainer::class)->due()['new_samples']);
    }

    public function test_a_failed_run_is_recorded_and_the_next_one_can_start(): void
    {
        $this->approvedSamples(1);
        $run = app(LoraTrainer::class)->start(true)['run'];

        $this->withToken(self::TRAIN_TOKEN)->postJson('/api/v1/nano-libo/training/failed', ['run' => $run, 'error' => 'CUDA out of memory'])->assertOk()->assertJsonPath('data.recorded', true);

        $this->assertSame(['failed', 'CUDA out of memory'], [DB::table('nano_libo_train_runs')->value('status'), DB::table('nano_libo_train_runs')->value('error')]);
        $this->assertSame('queued', app(LoraTrainer::class)->start(true)['reason']);
    }

    public function test_with_kaggle_keys_the_server_starts_the_private_notebook(): void
    {
        config(['chatflex.images.nano_libo.training.kaggle_username' => 'ayoub', 'chatflex.images.nano_libo.training.kaggle_key' => self::KAGGLE_KEY]);
        $this->approvedSamples(1);
        Http::fake(['www.kaggle.com/*' => Http::response(['ref' => '/ayoub/nano-libo-train', 'versionNumber' => 3])]);

        $this->assertTrue(app(LoraTrainer::class)->start(true)['started_on_kaggle']);

        Http::assertSent(function (ClientRequest $request) {
            $body = json_encode($request->data());

            return $request->url() === 'https://www.kaggle.com/api/v1/kernels/push' && $request['isPrivate'] === true && $request['enableGpu'] === true
                && $request['slug'] === 'ayoub/nano-libo-train' && str_contains($request['text'], 'kaggle_secrets')
                // The notebook that goes to Kaggle holds no key: they are Kaggle secrets on the other side.
                && ! str_contains($body, self::TRAIN_TOKEN) && ! str_contains($body, self::HF_TOKEN) && ! str_contains($body, self::KAGGLE_KEY);
        });
    }

    public function test_registering_the_first_uploaded_lora_by_hand(): void
    {
        Http::fake(['huggingface.co/*' => Http::response('', 200)]);

        $this->artisan('nano-libo:register-version', ['number' => 1, '--steps' => 2500, '--rank' => 16])->assertSuccessful();
        $this->artisan('nano-libo:register-version', ['number' => 1])->assertFailed();

        $version = DB::table('nano_libo_versions')->first();
        $this->assertSame(['nano-libo-v1', 'nano-libo-v1.safetensors', 'candidate', 2500, 16], [$version->name, $version->hf_file, $version->status, (int) $version->steps, (int) $version->rank]);
    }

    // ---- blind test + approval ----

    public function test_a_version_is_approved_only_when_the_owner_picked_it_in_the_blind_test(): void
    {
        config(['chatflex.images.nano_libo.fal.daily_usd' => 0.01]);
        $old = $this->version(1, 'approved');
        $new = $this->version(2);
        Http::fake(self::fal());
        $this->owner();

        $this->postJson("/admin/api/console/nano-libo/versions/{$new}/approve")->assertUnprocessable()->assertJsonPath('data.result', 'test_unfinished');
        $this->postJson("/admin/api/console/nano-libo/versions/{$new}/eval/start")->assertOk();
        // The owner's test is not held back by the customers' daily ceiling.
        $this->artisan('nano-libo:eval', ['--seconds' => 600])->assertSuccessful();

        $prompts = count(BlindEval::prompts());
        $this->assertSame(50, $prompts);
        $this->assertSame($prompts, DB::table('nano_libo_eval_pairs')->where('version_id', $new)->count());
        $this->assertSame(2 * $prompts, DB::table('image_draws')->where('provider', 'nano_libo_eval')->count());
        // Old and new are drawn from the same words and seed, each with its own LoRA link.
        $drawn = Http::recorded(fn (ClientRequest $request) => str_starts_with($request->url(), 'https://fal.run/'))->values();
        $this->assertSame($drawn[0][0]['seed'], $drawn[1][0]['seed']);
        $this->assertSame($drawn[0][0]['prompt'], $drawn[1][0]['prompt']);
        $this->assertCount(1, $drawn[0][0]['loras']);

        $pairs = $this->getJson("/admin/api/console/nano-libo/versions/{$new}/eval")->assertOk()->assertJsonCount($prompts, 'data.pairs')->json('data.pairs');
        // Nothing the console gets says which side is the new version.
        $this->assertSame(['id', 'prompt', 'picked'], array_keys($pairs[0]));
        $this->get('/admin/api/console/nano-libo/eval/'.$pairs[0]['id'].'/left')->assertOk()->assertHeader('content-type', 'image/png');
        $this->assertArrayNotHasKey('new', $this->getJson('/admin/api/console/nano-libo/training')->json('data.versions.0.eval'));

        // The owner prefers the OLD pictures: the candidate cannot be approved.
        foreach (DB::table('nano_libo_eval_pairs')->get() as $pair) {
            $this->postJson('/admin/api/console/nano-libo/eval/'.$pair->id, ['pick' => $pair->new_on_left ? 'right' : 'left'])->assertOk();
        }
        $this->postJson("/admin/api/console/nano-libo/versions/{$new}/approve")->assertUnprocessable()->assertJsonPath('data.result', 'not_chosen');
        $this->assertSame('approved', DB::table('nano_libo_versions')->where('id', $old)->value('status'));

        // The owner picks the new pictures: now it replaces the old version.
        foreach (DB::table('nano_libo_eval_pairs')->get() as $pair) {
            $this->postJson('/admin/api/console/nano-libo/eval/'.$pair->id, ['pick' => $pair->new_on_left ? 'left' : 'right'])->assertOk();
        }
        $this->assertSame($prompts, app(BlindEval::class)->summary($new)['new']);
        $this->postJson("/admin/api/console/nano-libo/versions/{$new}/approve")->assertOk()->assertJsonPath('data.result', 'approved');

        $this->assertSame(['retired', 'approved'], DB::table('nano_libo_versions')->orderBy('number')->pluck('status')->all());
        $this->assertSame(2, (int) app(LoraVersions::class)->approved()->number);
    }

    // ---- drawing with the LoRA on fal ----

    public function test_the_approved_lora_draws_on_fal_from_a_private_repo(): void
    {
        $this->version(1, 'approved');
        Http::fake(self::fal());
        $user = User::factory()->create();

        $this->assertNotNull(app(ImageMaker::class)->draw('old Tripoli medina alley', 7, [1024, 1024], null, $user->id));
        $this->assertNotNull(app(ImageMaker::class)->draw('bazin', 8, [1024, 1024], null, $user->id));

        // The server reads the private file with its own token and hands fal a copy on fal's storage.
        Http::assertSent(fn (ClientRequest $request) => $request->url() === 'https://huggingface.co/aljidar/nano-libo/resolve/main/nano-libo-v1.safetensors'
            && $request->hasHeader('Authorization', 'Bearer '.self::HF_TOKEN));
        Http::assertSent(fn (ClientRequest $request) => str_starts_with($request->url(), 'https://rest.fal.ai/storage/upload/initiate')
            && $request->hasHeader('Authorization', 'Key '.self::FAL_KEY) && str_contains($request->header('X-Fal-Object-Lifecycle-Preference')[0], 'expiration_duration_seconds'));
        Http::assertSent(fn (ClientRequest $request) => $request->url() === 'https://upload.fal.test/put/abc' && $request->method() === 'PUT' && strlen($request->body()) === 4096);
        Http::assertSent(function (ClientRequest $request) {
            return $request->url() === 'https://fal.run/fal-ai/flux-2/klein/4b/lora' && $request->hasHeader('Authorization', 'Key '.self::FAL_KEY)
                && $request['loras'] === [['path' => 'https://v3b.fal.media/files/b/store/lora-link.safetensors', 'scale' => 1.0]]
                && $request['seed'] === 7 && $request['image_size'] === ['width' => 1024, 'height' => 1024]
                // fal never gets the Hugging Face address or token.
                && ! str_contains(json_encode($request->data()), 'huggingface') && ! str_contains(json_encode($request->data()), self::HF_TOKEN);
        });
        // Copied once, used twice.
        $this->assertSame(1, Http::recorded(fn (ClientRequest $request) => str_contains($request->url(), 'huggingface.co'))->count());
        $this->assertSame(['nano_libo_fal', 'nano_libo_fal'], DB::table('image_draws')->pluck('provider')->all());
        $this->assertEqualsWithDelta(0.0105, (float) DB::table('image_draws')->value('cost_usd'), 0.0001);
    }

    public function test_fal_comes_after_our_gpu_and_before_cloudflare(): void
    {
        $this->version(1, 'approved');
        config(['chatflex.images.nano_libo.url' => 'https://libo.example/draw', 'chatflex.images.cloudflare.account_id' => 'acc', 'chatflex.images.cloudflare.token' => 'cf']);
        Http::fake(['libo.example/*' => Http::response('asleep', 503), 'api.cloudflare.com/*' => Http::response(['result' => ['image' => base64_encode(self::picture())]])] + self::fal());

        $this->assertNotNull(app(ImageMaker::class)->draw('a cat', 1));

        $this->assertSame('nano_libo_fal', DB::table('image_draws')->value('provider'));
        Http::assertNotSent(fn (ClientRequest $request) => str_contains($request->url(), 'cloudflare'));
        $urls = Http::recorded()->map(fn ($pair) => $pair[0]->url())->all();
        $this->assertStringContainsString('libo.example', $urls[0]);
    }

    public function test_the_daily_ceiling_stops_fal_and_the_next_provider_draws(): void
    {
        $this->version(1, 'approved');
        config(['chatflex.images.nano_libo.fal.daily_usd' => 0.025, 'chatflex.images.cloudflare.account_id' => 'acc', 'chatflex.images.cloudflare.token' => 'cf']);
        Http::fake(self::fal() + ['api.cloudflare.com/*' => Http::response(['result' => ['image' => base64_encode(self::picture())]])]);
        $maker = app(ImageMaker::class);

        foreach ([1, 2, 3] as $seed) {
            $this->assertNotNull($maker->draw('a cat', $seed, [1024, 1024]));
        }

        $this->assertSame(['nano_libo_fal', 'nano_libo_fal', 'cloudflare'], DB::table('image_draws')->orderBy('id')->pluck('provider')->all());
        $this->assertTrue(app(FalLora::class)->today()['stopped']);

        $this->travelTo(now('UTC')->addDay()->startOfDay()->addMinute());
        $this->assertFalse(app(FalLora::class)->today()['stopped']);
    }

    public function test_fal_is_skipped_without_an_approved_version_a_key_or_for_a_customers_photo(): void
    {
        Http::fake(self::fal() + ['image.pollinations.ai/*' => Http::response(self::picture(), 200)]);
        $fal = app(FalLora::class);

        $this->version(1, 'candidate');
        $this->assertFalse($fal->ready());
        $this->assertNull($fal->draw('a cat', 1, [768, 768]));

        DB::table('nano_libo_versions')->update(['status' => 'approved']);
        $this->assertTrue($fal->ready());
        $this->assertNull($fal->draw('Redraw this exact person', 1, [768, 768], 'photo.jpg'));
        $this->assertFalse(ImageMaker::canRestyle());

        config(['chatflex.images.nano_libo.fal.key' => '']);
        $this->assertFalse($fal->ready());
        Http::assertNotSent(fn (ClientRequest $request) => str_contains($request->url(), 'fal.'));
    }

    public function test_a_flagged_or_failed_fal_picture_falls_through(): void
    {
        $this->version(1, 'approved');
        DB::table('nano_libo_versions')->update(['serving_url' => 'https://v3b.fal.media/files/b/s/l.safetensors', 'serving_url_at' => now()]);
        Http::fake(['fal.run/*' => Http::sequence()
            ->push(['images' => [['url' => 'data:image/png;base64,'.base64_encode(self::picture())]], 'has_nsfw_concepts' => [true]])
            ->push(['detail' => 'Exhausted balance'], 403)]);
        $fal = app(FalLora::class);

        $this->assertNull($fal->draw('a cat', 1, [768, 768]));
        $this->assertNull($fal->draw('a cat', 2, [768, 768]));
        // Locked or out of balance: fal is left alone for a while.
        $this->assertNull($fal->draw('a cat', 3, [768, 768]));
        Http::assertSentCount(2);
    }

    public function test_no_token_key_or_private_link_reaches_the_log(): void
    {
        $logged = [];
        Log::listen(function ($message) use (&$logged) {
            $logged[] = $message->message.' '.json_encode($message->context);
        });
        config(['chatflex.images.nano_libo.training.kaggle_username' => 'ayoub', 'chatflex.images.nano_libo.training.kaggle_key' => self::KAGGLE_KEY]);
        $first = $this->version(1, 'approved');
        $this->approvedSamples(1);
        $secrets = 'Bearer '.self::HF_TOKEN.' Key '.self::FAL_KEY.' '.self::KAGGLE_KEY.' '.self::TRAIN_TOKEN;
        Http::fake([
            'huggingface.co/*' => Http::sequence()->push('denied '.$secrets, 401)->push(str_repeat('L', 4096))->push(str_repeat('L', 4096)),
            'rest.fal.ai/*' => Http::sequence()->push(['detail' => $secrets], 500)->push(['upload_url' => 'https://upload.fal.test/put/abc', 'file_url' => 'https://v3b.fal.media/files/b/store/private-link.safetensors']),
            'upload.fal.test/*' => Http::response('', 200),
            'fal.run/*' => Http::response(['detail' => $secrets], 500),
            'www.kaggle.com/*' => Http::response(['error' => 'bad credentials '.$secrets], 401),
        ]);
        $fal = app(FalLora::class);
        $version = fn () => DB::table('nano_libo_versions')->where('id', $first)->first();

        $this->assertNull($fal->servingUrl($version()));
        $this->assertNull($fal->servingUrl($version()));
        $this->assertNotNull($fal->servingUrl($version()));
        $this->assertNull($fal->draw('a cat', 1, [768, 768]));
        $this->assertFalse(app(LoraTrainer::class)->start(true)['started_on_kaggle']);

        $this->assertGreaterThanOrEqual(4, count($logged));
        foreach ($logged as $line) {
            foreach ([self::HF_TOKEN, self::FAL_KEY, self::KAGGLE_KEY, self::TRAIN_TOKEN, 'private-link', 'a cat'] as $secret) {
                $this->assertStringNotContainsString($secret, $line);
            }
        }
    }

    public function test_the_console_shows_fal_spend_and_the_training_state(): void
    {
        $this->version(1, 'approved');
        DB::table('image_draws')->insert(['provider' => 'nano_libo_fal', 'cost_usd' => 0.0105, 'created_at' => now()]);
        $this->owner();

        $this->getJson('/admin/api/console/spend')->assertOk()
            ->assertJsonPath('data.images.providers.4.provider', 'nano_libo_fal')->assertJsonPath('data.images.providers.4.ready', true)
            ->assertJsonPath('data.images.nano_libo_fal.daily_usd', 0.5)->assertJsonPath('data.images.nano_libo_fal.spent_usd', 0.0105);
        $this->getJson('/admin/api/console/nano-libo/training')->assertOk()
            ->assertJsonPath('data.set_up.hf_repo', true)->assertJsonPath('data.set_up.kaggle', false)
            ->assertJsonPath('data.versions.0.status', 'approved')->assertJsonPath('data.due.min_new_samples', 200)->assertJsonPath('data.due.min_days', 14);
    }
}
