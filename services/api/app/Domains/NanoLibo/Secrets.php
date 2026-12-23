<?php

namespace App\Domains\NanoLibo;

/** Error text that is safe to log, store and show: no tokens, and no addresses that carry a signature. */
final class Secrets
{
    public static function clean(string $text): string
    {
        foreach (['hf_token', 'kaggle_key', 'fal_key'] as $name) {
            $secret = trim((string) config('chatflex.nano_libo.'.$name, ''));
            if ($secret !== '') {
                $text = str_replace([$secret, rawurlencode($secret)], '***', $text);
            }
        }
        $text = (string) preg_replace('~https?://\S+~i', '[link]', $text);
        $text = (string) preg_replace('/\b(hf_[A-Za-z0-9]{8,}|KGAT_[A-Za-z0-9]{8,}|(?:Bearer|Basic|Key)\s+[A-Za-z0-9+\/=:._-]{8,})/', '***', $text);

        return mb_substr(trim($text), 0, 400);
    }
}
