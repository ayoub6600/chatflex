<?php

namespace App\Domains\Billing\Moamalat;

/** Moamalat's SecureHash: HMAC-SHA256 over the sorted "k=v&k=v" string, hex key as bytes, upper-case hex. */
final class MoamalatSigner
{
    public static function configured(): bool
    {
        $key = (string) config('moamalat.secret_key');

        return filled(config('moamalat.merchant_id')) && filled(config('moamalat.terminal_id'))
            && $key !== '' && strlen($key) % 2 === 0 && ctype_xdigit($key);
    }

    /** @param  array<string, string>  $fields */
    public static function sign(array $fields): string
    {
        ksort($fields);
        $parts = [];
        foreach ($fields as $key => $value) {
            $parts[] = $key.'='.$value;
        }

        return strtoupper(hash_hmac('sha256', implode('&', $parts), (string) hex2bin((string) config('moamalat.secret_key'))));
    }
}
