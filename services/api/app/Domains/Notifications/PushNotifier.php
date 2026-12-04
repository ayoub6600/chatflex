<?php

namespace App\Domains\Notifications;

use Illuminate\Support\Facades\DB;

/**
 * Tells a customer's phones about something that happened while the app may be closed.
 * Sends after the database change is saved and after the HTTP response, so a slow or
 * failed push never slows or breaks the action that caused it.
 */
class PushNotifier
{
    public function __construct(private readonly ApnsClient $apns) {}

    /**
     * @param  array{ar: array{0: string, 1: string}, en: array{0: string, 1: string}}  $text  title and body per language
     * @param  array<string, scalar>  $data
     */
    public function notify(int $userId, array $text, array $data = []): void
    {
        if (! $this->apns->configured()) {
            return;
        }
        DB::afterCommit(fn () => dispatch(fn () => $this->deliver($userId, $text, $data))->afterResponse());
    }

    /**
     * @param  array{ar: array{0: string, 1: string}, en: array{0: string, 1: string}}  $text
     * @param  array<string, scalar>  $data
     */
    public function deliver(int $userId, array $text, array $data = []): int
    {
        $sent = 0;
        foreach (DB::table('push_devices')->where('user_id', $userId)->limit(10)->get() as $device) {
            [$title, $body] = $text[$device->locale === 'en' ? 'en' : 'ar'];
            $result = $this->apns->send($device->token, $device->environment, [
                'aps' => ['alert' => ['title' => $title, 'body' => $body], 'sound' => 'default'],
            ] + $data);
            if ($result === 'gone') {
                DB::table('push_devices')->where('id', $device->id)->delete();
            } elseif ($result === 'sent') {
                $sent++;
            }
        }

        return $sent;
    }
}
