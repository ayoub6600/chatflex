<?php

namespace Tests\Feature;

use App\Domains\Ai\Search\ImageMaker;
use App\Domains\Identity\AccountDeletion;
use App\Domains\NanoLibo\Dataset;
use App\Domains\NanoLibo\Samples;
use App\Domains\NanoLibo\Secrets;
use App\Domains\NanoLibo\Trainer;
use App\Domains\NanoLibo\Versions;
use App\Models\Message;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Http\UploadedFile;
use Illuminate\Log\Events\MessageLogged;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;
use ZipArchive;

class NanoLiboTrainingTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

    private const TOKENS = ['hf_secretTokenForTests1', 'KGAT_secretKeyForTests2', 'fal-secret-key-for-tests-3'];

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
        Http::preventStrayRequests();
    }

    // ---- Consent and what may be collected ----

    public function test_nothing_is_collected_before_consent_and_the_setting_is_off_by_default(): void
    {
        $user = User::factory()->create();
        $this->actingAs($user, 'sanctum')->getJson('/api/v1/training-consent')->assertOk()
            ->assertJsonPath('data.enabled', false)->assertJsonPath('data.available', true)->assertJsonPath('data.pictures', 0);

        $this->drawFor($user);

        $this->assertDatabaseCount('nano_libo_samples', 0);
        $this->assertSame([], Storage::disk('local')->allFiles('nano-libo'));
    }

    public function test_a_guest_cannot_reach_the_setting(): void
    {
        $this->getJson('/api/v1/training-consent')->assertUnauthorized();
        $this->putJson('/api/v1/training-consent', ['enabled' => true])->assertUnauthorized();
    }

    public function test_after_consent_a_picture_waits_for_the_owner_and_withdrawal_deletes_it(): void
    {
        $user = User::factory()->create();
        $this->actingAs($user, 'sanctum')->putJson('/api/v1/training-consent', ['enabled' => true])->assertOk()->assertJsonPath('data.enabled', true);

        $this->drawFor($user->refresh());

        $this->assertDatabaseHas('nano_libo_samples', ['user_id' => $user->id, 'source' => 'customer', 'status' => 'pending', 'category' => 'food']);
        $path = DB::table('nano_libo_samples')->value('path');
        Storage::disk('local')->assertExists($path);
        // An export made meanwhile may hold a copy.
        Storage::disk('local')->put(Dataset::FOLDER.'/old.zip', 'zip');

        $this->putJson('/api/v1/training-consent', ['enabled' => false])->assertOk()->assertJsonPath('data.enabled', false)->assertJsonPath('data.pictures', 0);

        $this->assertDatabaseCount('nano_libo_samples', 0);
        $this->assertSame([], Storage::disk('local')->allFiles('nano-libo'));
        $this->assertNull($user->refresh()->train_consent_at);
        $this->assertNotNull($user->train_consent_withdrawn_at);
    }

    public function test_deleting_the_account_deletes_its_training_pictures(): void
    {
        $user = $this->consented();
        $this->sample(['source' => 'customer', 'user_id' => $user->id, 'status' => 'approved']);

        app(AccountDeletion::class)->delete($user);

        $this->assertDatabaseCount('nano_libo_samples', 0);
        $this->assertSame([], Storage::disk('local')->allFiles('nano-libo'));
    }

    public function test_known_minors_are_never_collected_from(): void
    {
        $user = $this->consented();
        DB::table('study_notes')->insert($this->fill('study_notes', ['user_id' => $user->id, 'grade' => 'prep']));

        $this->drawFor($user);

        $this->assertDatabaseCount('nano_libo_samples', 0);
        $this->actingAs($user, 'sanctum')->getJson('/api/v1/training-consent')->assertJsonPath('data.available', false);
        $this->putJson('/api/v1/training-consent', ['enabled' => true])->assertForbidden();
    }

    public function test_a_thumbs_down_takes_the_picture_out_and_keeps_later_ones_out(): void
    {
        $user = $this->consented();
        $message = $this->drawFor($user);
        $this->assertDatabaseCount('nano_libo_samples', 1);
        $rate = "/api/v1/conversations/{$message->conversation_id}/messages/{$message->id}/feedback";

        $this->actingAs($user, 'sanctum')->postJson($rate, ['rating' => 'up'])->assertOk();
        $this->assertSame(1, (int) DB::table('nano_libo_samples')->value('rating'));
        $this->postJson($rate, ['rating' => 'down'])->assertOk();

        $this->assertDatabaseCount('nano_libo_samples', 0);
        $this->assertSame([], Storage::disk('local')->allFiles('nano-libo'));
        $this->assertSame(0, $this->collect($user, ['p' => 'a big plate of bazeen'], message: $message->id));
    }

    public function test_personal_unsafe_and_google_drawn_pictures_are_never_collected(): void
    {
        $user = $this->consented();
        $this->checker();

        $this->assertSame(1, $this->collect($user, ['p' => 'a big plate of bazeen with eggs']));
        // Made from the customer's photo, or from another picture.
        $this->assertSame(0, $this->collect($user, ['p' => 'a plate of couscous', 'src' => str_repeat('a', 40).'.jpg']));
        $this->assertSame(0, $this->collect($user, ['p' => 'Redraw this exact person or photo as: a cartoon']));
        // The content check refuses the words.
        $this->assertSame(0, $this->collect($user, ['p' => 'a naked woman on the beach']));
        // Google's terms do not allow training on its pictures.
        $this->assertSame(0, $this->collect($user, ['p' => 'the Red Castle of Tripoli'], 'gemini'));
    }

    public function test_a_clear_face_or_no_content_check_keeps_a_picture_out(): void
    {
        $user = $this->consented();
        $this->checker(face: 'YES');
        $this->assertSame(0, $this->collect($user, ['p' => 'the old medina of Tripoli']));

        config(['chatflex.speech.gemini.key' => '', 'chatflex.safety.moderation' => false]);
        $this->assertSame(0, $this->collect($user, ['p' => 'a big plate of bazeen']));
    }

    public function test_captions_lose_phones_emails_names_and_quoted_words(): void
    {
        $caption = Samples::caption('A shop sign for Ayman Zarrouk, doctor named Salem Al-Werfalli, call 091-2345678 or +218 92 765 4321, '
            .'write to ayman.z@example.com, https://fb.com/ayman, sign says "Zarrouk Sweets", tray of baklava, no text, no letters', 'Ayman Zarrouk');

        foreach (['Ayman', 'Zarrouk', 'Salem', 'Werfalli', '2345678', '765', '@', 'http', '[', 'Sweets"'] as $private) {
            $this->assertStringNotContainsString($private, $caption);
        }
        $this->assertStringContainsString('tray of baklava', $caption);
    }

    // ---- Owner's review and the export ----

    public function test_owner_reviews_customer_pictures_without_seeing_who_made_them(): void
    {
        $user = $this->consented();
        $ids = [$this->sample(['source' => 'customer', 'user_id' => $user->id, 'status' => 'pending']), $this->sample(['source' => 'customer', 'user_id' => $user->id, 'status' => 'pending'])];
        $this->actingAs($user, 'web')->getJson('/admin/api/console/nano-libo/samples')->assertForbidden();
        $this->owner();

        $list = $this->getJson('/admin/api/console/nano-libo/samples')->assertOk()->assertJsonPath('meta.total', 2);
        $this->assertArrayNotHasKey('user_id', $list->json('data.0'));
        $this->get('/admin/api/console/nano-libo/samples/'.$ids[0].'/picture')->assertOk();
        $this->postJson('/admin/api/console/nano-libo/samples/review', ['ids' => [$ids[0]], 'decision' => 'approve'])->assertOk()->assertJsonPath('data.changed', 1);
        $this->postJson('/admin/api/console/nano-libo/samples/review', ['ids' => [$ids[1]], 'decision' => 'reject', 'reason' => 'مش واضحة'])->assertOk();

        $this->assertDatabaseHas('nano_libo_samples', ['id' => $ids[0], 'status' => 'approved']);
        $this->assertDatabaseHas('nano_libo_samples', ['id' => $ids[1], 'status' => 'rejected', 'reject_reason' => 'مش واضحة']);
        $this->assertCount(1, Storage::disk('local')->allFiles('nano-libo'));
        $this->getJson('/admin/api/console/nano-libo/training')->assertOk()->assertJsonPath('data.approved', 1)->assertJsonPath('data.pending', 0);
    }

    public function test_an_owner_upload_is_an_approved_sample_until_it_is_deleted(): void
    {
        $this->owner();
        $photo = UploadedFile::fake()->createWithContent('bazeen.png', (string) base64_decode(self::PNG));
        $id = $this->post('/admin/api/console/nano-libo/photos', ['category' => 'food', 'consent' => 'mine', 'note' => 'بازين', 'photo' => $photo])->assertCreated()->json('data.id');

        $this->assertDatabaseHas('nano_libo_samples', ['photo_id' => $id, 'source' => 'owner_upload', 'status' => 'approved']);
        $export = app(Dataset::class)->export();
        $this->assertStringContainsString('bazeen', $this->zip($export['path'])['00001.txt']);

        $this->deleteJson("/admin/api/console/nano-libo/photos/{$id}")->assertOk();
        $this->assertDatabaseCount('nano_libo_samples', 0);
    }

    public function test_the_export_holds_approved_pictures_once_with_captions_and_a_manifest(): void
    {
        $user = $this->consented();
        $gone = User::factory()->create();
        $this->sample(['caption' => 'bazeen on a plate', 'source' => 'customer', 'user_id' => $user->id], 'one');
        $this->sample(['caption' => 'the same picture', 'source' => 'customer', 'user_id' => $user->id], 'one');
        $this->sample(['caption' => 'waiting', 'source' => 'customer', 'user_id' => $user->id, 'status' => 'pending'], 'two');
        $this->sample(['caption' => 'refused', 'source' => 'customer', 'user_id' => $user->id, 'status' => 'rejected'], 'three');
        $this->sample(['caption' => 'no consent any more', 'source' => 'customer', 'user_id' => $gone->id], 'four');
        $this->sample(['category' => 'places'], 'five');

        $this->artisan('nano-libo:export-dataset')->assertSuccessful();

        $files = $this->zip(Storage::disk('local')->files(Dataset::FOLDER)[0]);
        $manifest = json_decode($files['manifest.json'], true);
        $this->assertSame(['00001.jpg', '00001.txt', '00002.jpg', '00002.txt', 'manifest.json'], collect($files)->keys()->sort()->values()->all());
        $this->assertSame(['five', 'one'], [$files['00001.jpg'], $files['00002.jpg']]);
        $this->assertSame([2, 1], [$manifest['count'], $manifest['skipped']['duplicate']]);

        config(['chatflex.nano_libo.max_photos' => 1]);
        $this->assertSame(1, app(Dataset::class)->export()['count']);
    }

    // ---- Training ----

    public function test_training_does_not_start_below_the_minimum_or_too_soon(): void
    {
        $this->keys();
        config(['chatflex.nano_libo.train_min_new' => 30]);
        $this->samples(29);
        Http::fake();
        $this->artisan('nano-libo:train')->assertSuccessful();
        $this->assertDatabaseCount('nano_libo_runs', 0);

        $this->samples(1);
        $this->assertNull(Trainer::waitingFor());
        DB::table('nano_libo_runs')->insert(['engine' => 'kaggle', 'status' => 'done', 'created_at' => now()->subDays(13), 'updated_at' => now()]);
        $this->assertSame('days', Trainer::waitingFor());
        $this->artisan('nano-libo:train')->assertSuccessful();
        $this->assertDatabaseCount('nano_libo_runs', 1);
        Http::assertNothingSent();

        DB::table('nano_libo_runs')->update(['created_at' => now()->subDays(15)]);
        $this->assertNull(Trainer::waitingFor());
        config(['chatflex.nano_libo.kaggle_key' => '']);
        $this->assertSame('kaggle', Trainer::waitingFor());
    }

    public function test_a_kaggle_run_ends_as_a_private_candidate_version_and_leaks_no_token(): void
    {
        $logged = [];
        Event::listen(MessageLogged::class, function (MessageLogged $event) use (&$logged): void {
            $logged[] = $event->message.json_encode($event->context);
        });
        $this->keys();
        $this->samples(200);
        $uploads = [];
        $notebook = 'RUNNING';
        Http::fake(function (ClientRequest $r) use (&$uploads, &$notebook) {
            $url = $r->url();
            if ($url === 'https://upload.kaggle.example/zip') {
                $uploads[] = $r->body();
            }

            return match (true) {
                str_ends_with($url, '/StartBlobUpload') => Http::response(['token' => 'blob', 'createUrl' => 'https://upload.kaggle.example/zip']),
                str_ends_with($url, '/GetDatasetStatus') => $uploads === [] || count($uploads) === 1 && ! isset($this->datasetMade) ? Http::response([], 404) : Http::response(['status' => 'READY']),
                str_ends_with($url, '/CreateDataset') => tap(Http::response(['status' => 'ok']), fn () => $this->datasetMade = true),
                str_ends_with($url, '/GetKernelSessionStatus') => Http::response(['status' => $notebook]),
                str_ends_with($url, '/ListKernelSessionOutput') => Http::response(['files' => [
                    ['fileName' => 'nano-libo.safetensors', 'url' => 'https://out.kaggle.example/lora'],
                    ['fileName' => 'eval.zip', 'url' => 'https://out.kaggle.example/eval'],
                    ['fileName' => 'result.json', 'url' => 'https://out.kaggle.example/result'],
                ]]),
                $url === 'https://out.kaggle.example/lora' => Http::response($this->lora()),
                $url === 'https://out.kaggle.example/eval' => Http::response($this->evalZip()),
                $url === 'https://out.kaggle.example/result' => Http::response(['pictures' => 200, 'steps' => 800, 'rank' => 16]),
                $url === 'https://huggingface.co/api/models/me/libo' => Http::response(['private' => true]),
                str_ends_with($url, '/info/lfs/objects/batch') => Http::response(['objects' => [['actions' => ['upload' => ['href' => 'https://lfs.example/put']]]]]),
                default => Http::response(['ok' => true]),
            };
        });

        $this->artisan('nano-libo:train')->assertSuccessful();
        $this->assertDatabaseHas('nano_libo_runs', ['status' => 'uploading', 'photos' => 200]);
        file_put_contents($temp = (string) tempnam(sys_get_temp_dir(), 'nl'), $uploads[0]);
        $sent = $this->readZip($temp);
        foreach (['train.py', 'requirements.txt', 'eval_prompts.txt', 'manifest.json', '00200.jpg', '00200.txt'] as $name) {
            $this->assertArrayHasKey($name, $sent);
        }
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/CreateDataset') && $r['isPrivate'] === true && $r['ownerSlug'] === 'libo-owner'
            && $r->hasHeader('Authorization', 'Bearer '.self::TOKENS[1]));
        $this->assertSame([], Storage::disk('local')->files(Dataset::FOLDER));

        $this->artisan('nano-libo:train')->assertSuccessful();
        $this->assertDatabaseHas('nano_libo_runs', ['status' => 'training']);
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/SaveKernel') && $r['isPrivate'] === true && $r['enableGpu'] === true
            && $r['datasetDataSources'] === ['libo-owner/nano-libo-training'] && ! str_contains($r['text'], 'secret'));

        $this->artisan('nano-libo:train')->assertSuccessful();
        $this->assertDatabaseHas('nano_libo_runs', ['status' => 'training']);
        $notebook = 'COMPLETE';
        $this->artisan('nano-libo:train')->assertSuccessful();

        $this->assertDatabaseHas('nano_libo_runs', ['status' => 'done']);
        $this->assertDatabaseHas('nano_libo_versions', ['number' => 1, 'status' => 'candidate', 'photos' => 200, 'eval_pairs' => 50, 'hf_path' => 'me/libo/nano-libo-v1.safetensors']);
        Storage::disk('local')->assertExists('nano-libo/loras/nano-libo-v1.safetensors');
        $this->assertSame(0, Trainer::newPhotos());
        $this->assertNull(Versions::current());
        // Kaggle keeps no pictures after the run.
        file_put_contents($temp, end($uploads));
        $this->assertSame(['empty.txt'], array_keys($this->readZip($temp)));
        Http::assertSent(function (ClientRequest $r) {
            if (! str_ends_with($r->url(), '/commit/main')) {
                return false;
            }
            $lines = array_map(fn ($line) => json_decode($line, true), explode("\n", $r->body()));
            $card = (string) base64_decode($lines[1]['value']['content']);

            return $lines[2]['value']['path'] === 'nano-libo-v1.safetensors' && str_contains($card, '| 200 |') && str_contains($card, 'بدون أي بيانات زباين')
                && $r->hasHeader('Authorization', 'Bearer '.self::TOKENS[0]);
        });
        $this->assertNoTokens(implode('', $logged).json_encode(DB::table('nano_libo_runs')->get()).json_encode(DB::table('nano_libo_versions')->get()));
    }

    public function test_a_public_repo_gets_nothing_and_the_version_is_kept(): void
    {
        $this->keys();
        Http::fake(['huggingface.co/api/models/me/libo' => Http::response(['private' => false])]);
        Storage::disk('local')->put('nano-libo/runs/1/x.safetensors', $this->lora());

        $version = app(Versions::class)->add('nano-libo/runs/1/x.safetensors', 20, [], 50);

        Http::assertSentCount(1);
        $this->assertDatabaseHas('nano_libo_versions', ['id' => $version->id, 'hf_path' => null]);
        Storage::disk('local')->assertExists($version->file);
    }

    public function test_a_failing_service_ends_the_run_without_writing_a_token_anywhere(): void
    {
        $logged = [];
        Event::listen(MessageLogged::class, function (MessageLogged $event) use (&$logged): void {
            $logged[] = $event->message.json_encode($event->context);
        });
        $this->keys();
        $this->samples(20);
        Http::fake(['api.kaggle.com/*' => Http::response(['message' => 'bad token '.self::TOKENS[1].' at https://api.kaggle.com/x?key=1'], 401)]);
        app(Trainer::class)->request();
        foreach (range(1, 3) as $ignored) {
            app(Trainer::class)->tick(false);
        }

        $run = DB::table('nano_libo_runs')->first();
        $this->assertSame('failed', $run->status);
        $this->assertStringContainsString('***', $run->error);
        $this->assertNotSame([], $logged);
        $this->assertNoTokens(implode('', $logged).json_encode($run));
        $this->assertNoTokens(Secrets::clean('Bearer '.self::TOKENS[0].' '.self::TOKENS[2]));
        foreach (['tools/nano_libo/train/kaggle_train.ipynb', 'tools/nano_libo/train/train.py'] as $file) {
            $this->assertDoesNotMatchRegularExpression('/hf_[A-Za-z0-9]{10}|KGAT_|UserSecretsClient/', (string) file_get_contents(base_path('../../'.$file)));
        }
    }

    public function test_an_existing_lora_is_added_and_its_paid_comparison_needs_the_shown_price(): void
    {
        $this->keys();
        $this->owner();
        $file = (string) tempnam(sys_get_temp_dir(), 'nl');
        file_put_contents($file, 'not a lora at all');
        Http::fake([
            'huggingface.co/api/models/me/libo' => Http::response(['private' => true]),
            'huggingface.co/me/libo.git/*' => Http::response(['objects' => [['size' => 1]]]),
            'huggingface.co/*' => Http::response(['ok' => true]),
            'fal.run/*' => Http::response(['images' => [['url' => 'data:image/jpeg;base64,'.self::PNG]]]),
        ]);
        $this->artisan('nano-libo:add-version', ['file' => $file])->assertFailed();
        file_put_contents($file, $this->lora());
        $this->artisan('nano-libo:add-version', ['file' => $file, '--photos' => 621, '--steps' => 2500, '--rank' => 16])->assertSuccessful();
        $this->assertFileExists($file);
        $version = DB::table('nano_libo_versions')->first();
        $this->assertSame(['candidate', 621, 'me/libo/nano-libo-v1.safetensors'], [$version->status, (int) $version->photos, $version->hf_path]);

        $url = '/admin/api/console/nano-libo/versions/'.$version->id;
        $this->postJson($url.'/choose', ['side' => 'a'])->assertConflict();
        $price = $this->getJson('/admin/api/console/nano-libo/training')->json('data.fal_compare_usd');
        $this->postJson($url.'/compare')->assertUnprocessable();
        $this->postJson($url.'/compare', ['cost_usd' => 0.01])->assertConflict();
        $this->postJson($url.'/compare', ['cost_usd' => $price])->assertStatus(202);
        foreach (range(1, 5) as $ignored) {
            app(Trainer::class)->tick();
        }

        $this->assertDatabaseHas('nano_libo_versions', ['id' => $version->id, 'eval_pairs' => 50]);
        $this->assertSame(100, DB::table('image_draws')->where('provider', 'nano_libo_eval')->count());
    }

    public function test_reported_suspended_and_school_accounts_are_left_out_of_training(): void
    {
        [$fine, $suspended, $school] = [$this->consented(), $this->consented(), $this->consented()];
        foreach ([$fine, $fine, $suspended, $school] as $i => $user) {
            $this->sample(['source' => 'customer', 'user_id' => $user->id, 'message_id' => $i + 1]);
        }
        $this->sample();
        $this->assertSame(5, Trainer::approvedPhotos());

        DB::table('content_reports')->insert(['reporter_id' => $fine->id, 'kind' => 'message', 'message_id' => 2, 'reason' => 'other', 'created_at' => now(), 'updated_at' => now()]);
        $suspended->forceFill(['suspended_at' => now()])->save();
        DB::table('study_notes')->insert($this->fill('study_notes', ['user_id' => $school->id, 'grade' => 'sec1']));

        $this->assertSame(2, Trainer::approvedPhotos());
        $this->assertSame(2, app(Dataset::class)->export()['count']);
    }

    public function test_fal_is_left_alone_for_a_while_when_it_has_no_balance(): void
    {
        $this->keys();
        $this->version(1, 'approved');
        Http::fake(['fal.run/*' => Http::response('no balance', 402), 'image.pollinations.ai/*' => Http::response(base64_decode(self::PNG))]);
        $maker = app(ImageMaker::class);
        $maker->draw('a cat', 1);
        $maker->draw('a cat', 2);

        $this->assertCount(1, Http::recorded(fn (ClientRequest $r) => str_contains($r->url(), 'fal.run')));
    }

    // ---- Blind choice ----

    public function test_the_owner_chooses_blind_and_only_the_new_side_approves_it(): void
    {
        $this->owner();
        $old = $this->version(1, 'approved');
        $new = $this->version(2, 'candidate', 'b');
        Storage::disk('local')->put(Versions::EVAL.'/v2/new/00.jpg', 'new');
        Storage::disk('local')->put(Versions::EVAL.'/v2/old/00.jpg', 'old');

        $shown = $this->getJson("/admin/api/console/nano-libo/versions/{$new}")->assertOk()->getContent().$this->getJson('/admin/api/console/nano-libo/training')->getContent();
        $this->assertStringNotContainsString('new_side', $shown);
        $picture = $this->get("/admin/api/console/nano-libo/versions/{$new}/pictures/0/b")->assertOk();
        $this->assertSame('new', $picture->streamedContent());
        $this->assertStringNotContainsString('new', (string) $picture->headers->get('Content-Disposition'));

        $this->postJson("/admin/api/console/nano-libo/versions/{$new}/choose", ['side' => 'b'])->assertOk()->assertJsonPath('data.approved', true);
        $this->assertDatabaseHas('nano_libo_versions', ['id' => $new, 'status' => 'approved']);
        $this->assertDatabaseHas('nano_libo_versions', ['id' => $old, 'status' => 'retired']);
        $this->postJson("/admin/api/console/nano-libo/versions/{$new}/choose", ['side' => 'a'])->assertConflict();

        $third = $this->version(3, 'candidate', 'a');
        $this->postJson("/admin/api/console/nano-libo/versions/{$third}/choose", ['side' => 'none'])->assertOk()->assertJsonPath('data.approved', false);
        $this->assertSame(2, (int) Versions::current()->number);
    }

    // ---- Drawing through fal ----

    public function test_fal_draws_with_the_last_approved_version(): void
    {
        $this->keys();
        $this->version(1, 'retired');
        $this->version(2, 'approved');
        $this->version(3, 'candidate');
        Http::fake(['fal.run/*' => Http::response(['images' => [['url' => 'data:image/png;base64,'.self::PNG]], 'has_nsfw_concepts' => [false]])]);
        $maker = app(ImageMaker::class);

        $this->assertNotNull($maker->draw('bazeen on a plate', 7, [1024, 1024]));

        $sent = Http::recorded()->first()[0];
        $this->assertSame('https://fal.run/fal-ai/flux-2/klein/4b/lora', $sent->url());
        $this->assertTrue($sent->hasHeader('Authorization', 'Key '.self::TOKENS[2]));
        $this->assertCount(1, $sent['loras']);
        $url = $sent['loras'][0]['path'];
        $this->assertStringEndsWith('/api/v1/nano-libo/nano-libo-v2.safetensors', strtok($url, '?'));
        $this->get(parse_url($url, PHP_URL_PATH).'?'.parse_url($url, PHP_URL_QUERY))->assertOk();
        $this->get(str_replace('v2', 'v3', parse_url($url, PHP_URL_PATH)).'?'.parse_url($url, PHP_URL_QUERY))->assertForbidden();
        $this->assertDatabaseHas('image_draws', ['provider' => 'nano_libo_fal', 'cost_usd' => 0.0105]);
        $this->assertSame('nano_libo_fal', $maker->drawn[0]['provider']);
    }

    public function test_fal_is_skipped_without_a_version_over_the_ceiling_or_when_it_fails(): void
    {
        $this->keys();
        $fal = Http::response('down', 500);
        Http::fake(['fal.run/*' => fn () => $fal, 'image.pollinations.ai/*' => Http::response(base64_decode(self::PNG))]);
        $maker = app(ImageMaker::class);

        $maker->draw('a cat', 1);
        Http::assertSentCount(1);
        $this->version(1, 'approved');
        $maker->draw('a cat', 2);
        Http::assertSentCount(3);
        $this->assertSame(['pollinations', 'pollinations'], DB::table('image_draws')->orderBy('id')->pluck('provider')->all());

        DB::table('image_draws')->insert(['provider' => 'nano_libo_fal', 'cost_usd' => 0.499, 'created_at' => now()]);
        $maker->draw('a cat', 3);
        Http::assertSentCount(4);
        // A photo is never sent to a model that cannot see it.
        $this->assertFalse(ImageMaker::canRestyle());
        $this->assertTrue(ImageMaker::canDrawMany());
    }

    // ---- Helpers ----

    private bool $datasetMade;

    private function keys(): void
    {
        config(['chatflex.nano_libo.hf_token' => self::TOKENS[0], 'chatflex.nano_libo.hf_repo' => 'me/libo', 'chatflex.nano_libo.kaggle_username' => 'libo-owner',
            'chatflex.nano_libo.kaggle_key' => self::TOKENS[1], 'chatflex.nano_libo.fal_key' => self::TOKENS[2]]);
    }

    private function assertNoTokens(string $text): void
    {
        foreach (self::TOKENS as $token) {
            $this->assertStringNotContainsString($token, $text);
        }
    }

    private function owner(): User
    {
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');

        return $owner;
    }

    private function consented(): User
    {
        $user = User::factory()->create();
        app(Samples::class)->consent($user, true);

        return $user;
    }

    /** A content check that finds nothing wrong, and a look for faces that answers $face. */
    private function checker(string $face = 'NO'): void
    {
        config(['chatflex.safety.moderation' => true, 'chatflex.speech.gemini.key' => 'g', 'chatflex.images.nano_libo.url' => 'https://libo.example/draw']);
        Http::fake([
            'libo.example/*' => fn () => Http::response(base64_decode(self::PNG).random_bytes(8)),
            '*generateContent' => fn (ClientRequest $r) => Http::response(['candidates' => [['content' => ['parts' => [
                ['text' => str_contains($r->body(), 'recognisable') ? $face : '{"blocked": false, "category": "none"}'],
            ]]]]]),
        ]);
    }

    /** The app asks for the picture a reply promised. */
    private function drawFor(User $user): Message
    {
        $this->checker();
        $conversation = DB::table('conversations')->insertGetId(['user_id' => $user->id, 'title' => 'صور', 'created_at' => now(), 'updated_at' => now()]);
        $message = new Message;
        $message->forceFill(['conversation_id' => $conversation, 'role' => 'assistant',
            'content' => 'هاك'.ImageMaker::pending(['n' => 1, 'p' => 'a big plate of bazeen with eggs', 'seed' => 3, 'w' => 1024, 'h' => 1024])])->save();
        $this->actingAs($user, 'sanctum')->postJson("/api/v1/conversations/{$conversation}/messages/{$message->id}/draw")->assertOk();
        $this->assertStringContainsString('/api/v1/pictures/', $message->refresh()->content);

        return $message;
    }

    /** @param  array<string, mixed>  $job */
    private function collect(User $user, array $job, string $provider = 'nano_libo', int $message = 999): int
    {
        $name = ImageMaker::keep(base64_decode(self::PNG).random_bytes(8), 'png');

        return app(Samples::class)->collect($user->id, $message, $job, [['name' => $name, 'provider' => $provider]]);
    }

    /** @param  array<string, mixed>  $values */
    private function sample(array $values = [], ?string $bytes = null): int
    {
        $path = 'nano-libo/customers/'.bin2hex(random_bytes(8)).'.jpg';
        Storage::disk('local')->put($path, $bytes ?? random_bytes(16));

        return DB::table('nano_libo_samples')->insertGetId($values + ['source' => 'owner_upload', 'path' => $path, 'caption' => 'x', 'category' => 'food',
            'status' => 'approved', 'created_at' => now(), 'updated_at' => now()]);
    }

    private function samples(int $count): void
    {
        for ($i = 0; $i < $count; $i++) {
            $this->sample();
        }
    }

    private function version(int $number, string $status, string $side = 'a'): int
    {
        $file = Versions::FOLDER."/nano-libo-v{$number}.safetensors";
        Storage::disk('local')->put($file, $this->lora());

        return DB::table('nano_libo_versions')->insertGetId(['number' => $number, 'file' => $file, 'status' => $status, 'hf_path' => 'me/libo/x', 'photos' => 50,
            'eval_new_side' => $side, 'eval_pairs' => 1, 'created_at' => now(), 'updated_at' => now()]);
    }

    private function lora(): string
    {
        $header = (string) json_encode(['transformer.x.lora_A.weight' => ['dtype' => 'BF16', 'shape' => [1], 'data_offsets' => [0, 2]]]);

        return pack('P', strlen($header)).$header.'ab';
    }

    private function evalZip(): string
    {
        $file = (string) tempnam(sys_get_temp_dir(), 'nl');
        $zip = new ZipArchive;
        $zip->open($file, ZipArchive::OVERWRITE);
        for ($i = 0; $i < 50; $i++) {
            $zip->addFromString(sprintf('new/%02d.jpg', $i), 'new'.$i);
            $zip->addFromString(sprintf('old/%02d.jpg', $i), 'old'.$i);
        }
        $zip->close();

        return (string) file_get_contents($file);
    }

    /** @return array<string, string> */
    private function zip(string $path): array
    {
        return $this->readZip(Storage::disk('local')->path($path));
    }

    /** @return array<string, string> */
    private function readZip(string $file): array
    {
        $zip = new ZipArchive;
        $this->assertTrue($zip->open($file));
        $files = [];
        for ($i = 0; $i < $zip->numFiles; $i++) {
            $files[(string) $zip->getNameIndex($i)] = (string) $zip->getFromIndex($i);
        }

        return $files;
    }

    /**
     * @param  array<string, mixed>  $values
     * @return array<string, mixed>
     */
    private function fill(string $table, array $values): array
    {
        foreach (DB::getSchemaBuilder()->getColumns($table) as $column) {
            if (! $column['nullable'] && $column['default'] === null && ! $column['auto_increment'] && ! isset($values[$column['name']])) {
                $values[$column['name']] = in_array($column['type_name'], ['integer', 'numeric'], true) ? 1 : '[]';
            }
        }

        return $values;
    }
}
