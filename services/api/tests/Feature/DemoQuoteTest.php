<?php

namespace Tests\Feature;

use Illuminate\Http\UploadedFile;
use Tests\TestCase;

class DemoQuoteTest extends TestCase
{
    public function test_a_valid_invoice_image_receives_a_mock_quote(): void
    {
        $this->postJson('/api/v1/demo/quotes', [
            'image' => UploadedFile::fake()->image('invoice.jpg'),
            'prompt' => 'اشرح الفاتورة',
        ])->assertOk()->assertJsonPath('data.units', 2)->assertJsonPath('data.provider', 'mock');
    }

    public function test_missing_image_and_prompt_are_rejected(): void
    {
        $this->postJson('/api/v1/demo/quotes', [])
            ->assertUnprocessable()
            ->assertJsonValidationErrors(['image', 'prompt']);
    }

    public function test_non_image_upload_is_rejected(): void
    {
        $this->postJson('/api/v1/demo/quotes', [
            'image' => UploadedFile::fake()->create('document.txt', 10, 'text/plain'),
            'prompt' => 'اشرح الفاتورة',
        ])->assertUnprocessable()->assertJsonValidationErrors('image');
    }

    public function test_demo_endpoint_is_unavailable_in_production(): void
    {
        app()['env'] = 'production';

        $this->postJson('/api/v1/demo/quotes', [])->assertNotFound();
    }
}
