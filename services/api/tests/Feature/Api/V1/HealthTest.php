<?php

namespace Tests\Feature\Api\V1;

use Tests\TestCase;

class HealthTest extends TestCase
{
    public function test_health_endpoint_describes_the_api(): void
    {
        $this->getJson('/api/v1/health')->assertOk()->assertExactJson([
            'status' => 'ok',
            'version' => 'v1',
        ]);
    }

    public function test_model_catalog_is_safe_mock_data(): void
    {
        $this->getJson('/api/v1/models')->assertOk()
            ->assertJsonPath('meta.provider', 'mock')
            ->assertJsonPath('meta.live', false)
            ->assertJsonCount(2, 'data');
    }
}
