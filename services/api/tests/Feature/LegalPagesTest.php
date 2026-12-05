<?php

namespace Tests\Feature;

use Tests\TestCase;

class LegalPagesTest extends TestCase
{
    public function test_privacy_and_terms_pages_are_public(): void
    {
        $this->get('/privacy')->assertOk()->assertSee('سياسة الخصوصية')->assertSee('Privacy Policy');
        $this->get('/terms')->assertOk()->assertSee('شروط الاستخدام')->assertSee('Terms of Use');
    }
}
