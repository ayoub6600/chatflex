<?php

namespace App\Notifications;

use App\Domains\Identity\AccountMail;
use Illuminate\Auth\Notifications\VerifyEmail;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldBeEncrypted;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Notifications\Messages\MailMessage;
use Illuminate\Support\Facades\URL;

class AccountEmailVerification extends VerifyEmail implements ShouldBeEncrypted, ShouldQueue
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
        $signed = URL::temporarySignedRoute('verification.verify', now()->addMinutes(60), [
            'id' => $notifiable->getKey(), 'hash' => sha1($notifiable->getEmailForVerification()),
        ], absolute: false);
        parse_str(parse_url($signed, PHP_URL_QUERY), $query);
        $url = AccountMail::link('verify-email', [
            'id' => $notifiable->getKey(), 'hash' => sha1($notifiable->getEmailForVerification()),
            'expires' => $query['expires'], 'signature' => $query['signature'],
        ]);

        return (new MailMessage)
            ->subject($arabic ? 'تأكيد بريدك في ChatFlex' : 'Verify your ChatFlex email')
            ->greeting($arabic ? 'أهلًا بك' : 'Hello')
            ->line($arabic ? 'افتح الرابط ثم اضغط تأكيد البريد داخل ChatFlex. الرابط صالح لمدة ساعة.' : 'Open the link, then select Verify email in ChatFlex. This link is valid for one hour.')
            ->action($arabic ? 'افتح ChatFlex' : 'Open ChatFlex', $url)
            ->line($arabic ? 'إذا لم تطلب هذا، تجاهل الرسالة. لا تشارك الرابط مع أحد.' : 'If you did not request this, ignore this email. Do not share the link.')
            ->salutation('ChatFlex')
            ->view('mail.account');
    }
}
