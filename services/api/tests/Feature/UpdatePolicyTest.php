<?php

namespace Tests\Feature;

use Tests\TestCase;

class UpdatePolicyTest extends TestCase
{
    public function test_returns_policy_for_the_requested_platform(): void
    {
        config(['chatflex.updates.android' => ['min_build' => 12, 'url' => 'https://play.google.com/store/apps/details?id=com.chatflex']]);
        $this->getJson('/api/v1/app/update-policy?platform=android')->assertOk()
            ->assertJsonPath('data.min_build', 12)->assertHeader('Cache-Control', 'no-store, private');
        $this->getJson('/api/v1/app/update-policy?platform=web')->assertUnprocessable();
    }
}
