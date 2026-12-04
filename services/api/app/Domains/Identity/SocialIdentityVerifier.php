<?php

namespace App\Domains\Identity;

use Firebase\JWT\JWK;
use Firebase\JWT\JWT;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use UnexpectedValueException;

/**
 * Verifies Google and Apple ID tokens locally against the providers' published
 * signing keys. Only the signature, issuer, audience, expiry and (for Apple)
 * nonce are trusted; nothing else from the client is.
 */
class SocialIdentityVerifier
{
    private const PROVIDERS = [
        'google' => [
            'jwks' => 'https://www.googleapis.com/oauth2/v3/certs',
            'issuers' => ['https://accounts.google.com', 'accounts.google.com'],
        ],
        'apple' => [
            'jwks' => 'https://appleid.apple.com/auth/keys',
            'issuers' => ['https://appleid.apple.com'],
        ],
    ];

    /** @return list<string> */
    public static function audiences(string $provider): array
    {
        $ids = match ($provider) {
            'google' => [config('services.google.ios_client_id'), config('services.google.web_client_id')],
            'apple' => [config('services.apple.bundle_id'), config('services.apple.web_service_id')],
            default => [],
        };

        return array_values(array_filter(array_map(fn ($id) => is_string($id) ? trim($id) : '', $ids)));
    }

    public static function enabled(string $provider): bool
    {
        return self::audiences($provider) !== [];
    }

    /**
     * @throws UnexpectedValueException when the token cannot be trusted.
     */
    public function verify(string $provider, string $idToken, ?string $rawNonce = null): SocialIdentity
    {
        $settings = self::PROVIDERS[$provider] ?? throw new UnexpectedValueException('unsupported_provider');
        $audiences = self::audiences($provider);
        if ($audiences === []) {
            throw new UnexpectedValueException('provider_not_configured');
        }

        $claims = $this->decode($provider, $settings['jwks'], $idToken);

        if (! in_array($claims->iss ?? null, $settings['issuers'], true)) {
            throw new UnexpectedValueException('wrong_issuer');
        }
        $tokenAudiences = is_array($claims->aud ?? null) ? $claims->aud : [$claims->aud ?? null];
        if (array_intersect($tokenAudiences, $audiences) === []) {
            throw new UnexpectedValueException('wrong_audience');
        }
        if (! is_string($claims->sub ?? null) || $claims->sub === '') {
            throw new UnexpectedValueException('missing_subject');
        }
        if ($provider === 'apple' && $rawNonce !== null) {
            if (! is_string($claims->nonce ?? null) || ! hash_equals($claims->nonce, hash('sha256', $rawNonce))) {
                throw new UnexpectedValueException('wrong_nonce');
            }
        }

        $email = is_string($claims->email ?? null) ? mb_strtolower(trim($claims->email)) : null;
        // Google sends a boolean; Apple has sent both booleans and "true"/"false" strings.
        $verified = filter_var($claims->email_verified ?? false, FILTER_VALIDATE_BOOLEAN);
        $name = is_string($claims->name ?? null) ? trim($claims->name) : null;

        return new SocialIdentity($provider, $claims->sub, $email ?: null, $verified && $email !== null, $name ?: null);
    }

    private function decode(string $provider, string $jwksUrl, string $idToken): object
    {
        JWT::$leeway = 60;
        $cacheKey = "social-auth:jwks:{$provider}";
        try {
            return JWT::decode($idToken, JWK::parseKeySet($this->keySet($cacheKey, $jwksUrl), 'RS256'));
        } catch (UnexpectedValueException $error) {
            // Keys rotate: refetch once when the token names a key we have not seen.
            if (! str_contains($error->getMessage(), '"kid"')) {
                throw $error;
            }
            Cache::forget($cacheKey);

            return JWT::decode($idToken, JWK::parseKeySet($this->keySet($cacheKey, $jwksUrl), 'RS256'));
        }
    }

    /** @return array<string, mixed> */
    private function keySet(string $cacheKey, string $url): array
    {
        return Cache::remember($cacheKey, now()->addHours(6), function () use ($url): array {
            $response = Http::timeout(8)->acceptJson()->get($url)->throw();
            $keys = $response->json();
            if (! is_array($keys) || ! is_array($keys['keys'] ?? null) || $keys['keys'] === []) {
                throw new UnexpectedValueException('invalid_key_set');
            }

            return $keys;
        });
    }
}
