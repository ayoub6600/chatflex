<?php

namespace App\Domains\Notifications;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Sends straight to Apple (APNs, HTTP/2) with a token-based .p8 key: no Firebase,
 * no third party. Does nothing until APNS_KEY_ID, APNS_TEAM_ID and the key file are set.
 */
class ApnsClient
{
    public function configured(): bool
    {
        return $this->keyId() !== '' && $this->teamId() !== '' && $this->privateKey() !== null;
    }

    /**
     * @param  array<string, mixed>  $payload
     * @return 'sent'|'gone'|'failed'
     */
    public function send(string $token, string $environment, array $payload): string
    {
        $host = $environment === 'sandbox' ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com';
        try {
            $response = Http::withOptions(['version' => 2.0])->timeout(10)
                ->withHeaders([
                    'authorization' => 'bearer '.$this->jwt(),
                    'apns-topic' => (string) config('chatflex.apns.bundle_id'),
                    'apns-push-type' => 'alert',
                    'apns-priority' => '10',
                ])->withBody(json_encode($payload, JSON_UNESCAPED_UNICODE), 'application/json')
                ->post($host.'/3/device/'.$token);
        } catch (\Throwable $e) {
            Log::warning('APNs request failed', ['error' => $e->getMessage()]);

            return 'failed';
        }
        if ($response->successful()) {
            return 'sent';
        }
        $reason = (string) $response->json('reason');
        if ($response->status() === 410 || in_array($reason, ['BadDeviceToken', 'Unregistered', 'DeviceTokenNotForTopic'], true)) {
            return 'gone';
        }
        Log::warning('APNs refused a notification', ['status' => $response->status(), 'reason' => $reason]);

        return 'failed';
    }

    /** Apple accepts the same signed token for up to an hour; reuse it for 50 minutes. */
    private function jwt(): string
    {
        return Cache::remember('apns:jwt:'.$this->keyId(), 3000, function (): string {
            $encode = fn (string $data) => rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
            $head = $encode(json_encode(['alg' => 'ES256', 'kid' => $this->keyId()]));
            $claims = $encode(json_encode(['iss' => $this->teamId(), 'iat' => time()]));
            $der = '';
            openssl_sign($head.'.'.$claims, $der, $this->privateKey(), OPENSSL_ALGO_SHA256);

            return $head.'.'.$claims.'.'.$encode(self::derToRaw($der));
        });
    }

    /** OpenSSL gives an ASN.1 DER signature; JWT wants the raw 64-byte R||S. */
    public static function derToRaw(string $der): string
    {
        $offset = 3 + (ord($der[1]) & 0x80 ? 1 : 0);
        $rLength = ord($der[$offset]);
        $r = substr($der, $offset + 1, $rLength);
        $offset += 2 + $rLength;
        $sLength = ord($der[$offset]);
        $s = substr($der, $offset + 1, $sLength);

        $fix = fn (string $part) => str_pad(ltrim($part, "\0"), 32, "\0", STR_PAD_LEFT);

        return $fix($r).$fix($s);
    }

    private function privateKey(): ?\OpenSSLAsymmetricKey
    {
        $path = (string) config('chatflex.apns.key_path');
        if ($path === '' || ! is_readable($path)) {
            return null;
        }
        $key = openssl_pkey_get_private((string) file_get_contents($path));

        return $key === false ? null : $key;
    }

    private function keyId(): string
    {
        return (string) config('chatflex.apns.key_id');
    }

    private function teamId(): string
    {
        return (string) config('chatflex.apns.team_id');
    }
}
