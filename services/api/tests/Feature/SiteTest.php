<?php

namespace Tests\Feature;

use Tests\TestCase;

/** The public showcase website at / (Arabic) and /en. */
class SiteTest extends TestCase
{
    public function test_arabic_home_is_rtl_and_links_to_the_app_and_legal_pages(): void
    {
        $this->get('/')->assertOk()
            ->assertSee('<html lang="ar" dir="rtl">', false)
            ->assertSee('احكي بالليبي')
            ->assertSee('href="/app/"', false)
            ->assertSee('href="/privacy"', false)
            ->assertSee('href="/terms"', false)
            ->assertSee('href="/account/delete"', false)
            ->assertSee('قريبًا على الآيفون');
    }

    public function test_english_home_shows_store_links_once_set(): void
    {
        config(['chatflex.site.app_store_url' => 'https://apps.apple.com/app/id1']);

        $this->get('/en')->assertOk()
            ->assertSee('<html lang="en" dir="ltr">', false)
            ->assertSee('Speak Libyan')
            ->assertSee('https://apps.apple.com/app/id1', false)
            ->assertDontSee('Coming soon');
    }

    public function test_every_picture_and_font_on_the_page_exists(): void
    {
        preg_match_all('~/site/([\w.-]+)~', (string) $this->get('/')->getContent(), $files);

        $this->assertNotEmpty($files[1]);
        foreach (array_unique($files[1]) as $file) {
            $this->assertFileExists(public_path('site/'.$file));
        }
    }
}
