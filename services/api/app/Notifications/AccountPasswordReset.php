<?php

namespace App\Notifications;

use App\Domains\Identity\AccountMail;
use Illuminate\Auth\Notifications\ResetPassword;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldBeEncrypted;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Notifications\Messages\MailMessage;

class AccountPasswordReset extends ResetPassword implements ShouldBeEncrypted, ShouldQueue
{
    use Queueable;

    public int $tries = 3;

    /** @return array<int, int> */
    public function backoff(): array
    {
        return [30, 120, 300];
    }

    public function toMail($notifiable): MailMessage
    {
        $arabic = app()->getLocale() === 'ar';
        $minutes = (int) config('auth.passwords.users.expire');
        $url = AccountMail::link('reset-password', ['token' => $this->token, 'email' => $notifiable->getEmailForPasswordReset()]);

        return (new MailMessage)
            ->subject($arabic ? 'استرجاع كلمة مرور ChatFlex' : 'Reset your ChatFlex password')
            ->greeting($arabic ? 'أهلًا بك' : 'Hello')
            ->line($arabic ? 'وصلنا طلب لاسترجاع كلمة مرور حسابك.' : 'We received a request to reset your account password.')
            ->action($arabic ? 'اختيار كلمة مرور جديدة' : 'Choose a new password', $url)
            ->line($arabic ? "تنتهي صلاحية الرابط بعد {$minutes} دقيقة، ويُستخدم مرة واحدة." : "This link expires in {$minutes} minutes and can be used once.")
            ->line($arabic ? 'إذا لم تطلب هذا، تجاهل الرسالة. لا تشارك الرابط مع أحد.' : 'If you did not request this, ignore this email. Do not share the link.')
            ->salutation('ChatFlex')
            ->view('mail.account');
    }
}
