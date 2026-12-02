<?php

namespace Tests\Feature;

use App\Models\User;
use App\Notifications\AccountEmailVerification;
use App\Notifications\AccountPasswordReset;
use PHPUnit\Framework\Attributes\TestWith;
use Tests\TestCase;

class AccountMailRenderingTest extends TestCase
{
    #[TestWith(['ar', 'rtl', 'استرجاع كلمة مرور ChatFlex'])]
    #[TestWith(['en', 'ltr', 'Reset your ChatFlex password'])]
    public function test_renders_localized_mail_with_a_trusted_action_and_no_user_supplied_markup(string $locale, string $direction, string $subject): void
    {
        $this->app->setLocale($locale);
        config(['chatflex.account_mail.app_url' => 'https://chatflex.example.test']);
        $user = User::factory()->make(['name' => '<script>alert(1)</script>', 'email' => 'owner+test@example.test']);

        $mail = (new AccountPasswordReset('proof'))->toMail($user);
        $html = (string) $mail->render();

        $this->assertSame($subject, $mail->subject);
        $this->assertStringContainsString('dir="'.$direction.'"', $html);
        $this->assertStringContainsString('https://chatflex.example.test/#/reset-password?', $html);
        $this->assertStringContainsString('owner%2Btest%40example.test', $mail->actionUrl);
        $this->assertStringNotContainsString('<script>', $html);
    }

    public function test_renders_an_arabic_verification_email_with_a_confirmation_page_instead_of_an_automatic_action(): void
    {
        $this->freezeTime();
        $this->app->setLocale('ar');
        config(['chatflex.account_mail.app_url' => 'https://chatflex.example.test']);
        $user = User::factory()->make(['id' => 7]);

        $mail = (new AccountEmailVerification)->toMail($user);

        $this->assertSame('تأكيد بريدك في ChatFlex', $mail->subject);
        $this->assertStringStartsWith('https://chatflex.example.test/#/verify-email?', $mail->actionUrl);
        $this->assertStringContainsString('dir="rtl"', (string) $mail->render());
    }
}
