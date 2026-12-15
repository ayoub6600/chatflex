<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class NanoLiboPhotosTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

    public function test_owner_uploads_lists_views_and_deletes_training_photos(): void
    {
        Storage::fake('local');
        $this->actingAs(User::factory()->create(), 'web');
        $this->getJson('/admin/api/console/nano-libo/photos')->assertForbidden();

        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');
        $photo = UploadedFile::fake()->createWithContent('bazeen.png', base64_decode(self::PNG));

        $id = $this->post('/admin/api/console/nano-libo/photos', ['category' => 'food', 'consent' => 'mine', 'note' => 'بازين', 'photo' => $photo])
            ->assertCreated()->json('data.id');
        $this->post('/admin/api/console/nano-libo/photos', ['category' => 'cars', 'consent' => 'mine', 'photo' => $photo], ['Accept' => 'application/json'])
            ->assertUnprocessable();
        $this->post('/admin/api/console/nano-libo/photos', ['category' => 'food', 'consent' => 'mine',
            'photo' => UploadedFile::fake()->createWithContent('x.php', '<?php echo 1;')], ['Accept' => 'application/json'])->assertUnprocessable();

        $this->getJson('/admin/api/console/nano-libo/photos')->assertOk()
            ->assertJsonPath('data.counts.food', 1)->assertJsonPath('data.total', 1)->assertJsonPath('data.recent.0.note', 'بازين');
        $this->get("/admin/api/console/nano-libo/photos/{$id}")->assertOk();
        $this->deleteJson("/admin/api/console/nano-libo/photos/{$id}")->assertOk();
        $this->getJson('/admin/api/console/nano-libo/photos')->assertJsonPath('data.total', 0);
        $this->assertSame([], Storage::disk('local')->allFiles('nano-libo'));
    }
}
