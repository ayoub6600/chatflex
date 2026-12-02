<?php

namespace App\Domains\Identity;

final class AccountMail
{
    public static function available(): bool
    {
        if (! config('chatflex.account_mail.enabled') || self::baseUrl() === null) {
            return false;
        }
        $transport = config('mail.mailers.'.config('mail.default').'.transport');

        return in_array($transport, ['smtp', 'sendmail', 'ses', 'ses-v2', 'mailgun', 'postmark', 'resend'], true)
            || (app()->environment('testing') && $transport === 'array');
    }

    /** @param array<string, int|string> $parameters */
    public static function link(string $screen, array $parameters): string
    {
        $baseUrl = self::baseUrl();
        if ($baseUrl === null) {
            throw new \LogicException('A trusted public application URL is required.');
        }

        return $baseUrl.'/#/'.$screen.'?'.http_build_query($parameters, '', '&', PHP_QUERY_RFC3986);
    }

    private static function baseUrl(): ?string
    {
        $value = config('chatflex.account_mail.app_url');
        if (! is_string($value) || ! filter_var($value, FILTER_VALIDATE_URL)) {
            return null;
        }
        $parts = parse_url($value);
        if (isset($parts['user']) || isset($parts['pass']) || isset($parts['query']) || isset($parts['fragment'])) {
            return null;
        }
        $secure = $parts['scheme'] === 'https';
        $local = app()->environment('local', 'testing') && $parts['scheme'] === 'http'
            && in_array($parts['host'], ['localhost', '127.0.0.1'], true);

        return $secure || $local ? rtrim($value, '/') : null;
    }
}
