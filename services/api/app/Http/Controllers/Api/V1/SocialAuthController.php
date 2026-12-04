<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Identity\SocialIdentity;
use App\Domains\Identity\SocialIdentityVerifier;
use App\Http\Controllers\Controller;
use App\Models\SocialAccount;
use App\Models\User;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\RequestException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

class SocialAuthController extends Controller
{
    /** Public client identifiers the apps need to show and start each button. */
    public function config(): JsonResponse
    {
        return response()->json(['data' => [
            'google' => [
                'enabled' => SocialIdentityVerifier::enabled('google'),
                'ios_client_id' => config('services.google.ios_client_id') ?: null,
                'web_client_id' => config('services.google.web_client_id') ?: null,
            ],
            'apple' => [
                'enabled' => SocialIdentityVerifier::enabled('apple'),
                'ios_enabled' => filled(config('services.apple.bundle_id')),
                'web_service_id' => config('services.apple.web_service_id') ?: null,
                'web_redirect_uri' => config('services.apple.web_redirect_uri') ?: null,
            ],
        ]])->header('Cache-Control', 'public, max-age=300');
    }

    public function authenticate(Request $request, SocialIdentityVerifier $verifier): JsonResponse
    {
        $data = $request->validate([
            'provider' => ['required', 'in:google,apple'],
            'id_token' => ['required', 'string', 'max:8192'],
            'nonce' => ['required_if:provider,apple', 'nullable', 'string', 'min:16', 'max:128'],
            'name' => ['nullable', 'string', 'max:120'],
            'device_name' => ['required', 'string', 'max:100'],
        ]);

        if (! SocialIdentityVerifier::enabled($data['provider'])) {
            return $this->failure('provider_not_configured', 'هذه الطريقة غير مفعلة حاليًا.', 503);
        }

        try {
            $identity = $verifier->verify($data['provider'], $data['id_token'], $data['nonce'] ?? null);
        } catch (ConnectionException|RequestException) {
            Log::warning('Social sign-in keys could not be fetched.', ['provider' => $data['provider']]);

            return $this->failure('provider_unavailable', 'تعذر الاتصال بالخدمة، جرب بعد شوية.', 503);
        } catch (\UnexpectedValueException|\DomainException|\InvalidArgumentException) {
            return $this->failure('invalid_social_token', 'ما قدرناش نتأكد من الحساب. جرب مرة ثانية.', 422);
        }

        try {
            $user = $this->resolveUser($identity, $data['name'] ?? null);
        } catch (UniqueConstraintViolationException) {
            // A parallel request linked the same identity first; use it.
            $user = $this->resolveUser($identity, $data['name'] ?? null);
        }
        if ($user === null) {
            return $this->failure('email_required', 'لازم نوصلوا لإيميل مؤكد من الحساب باش نكملوا.', 422);
        }
        if ($user->suspended_at !== null) {
            return $this->failure('account_suspended', 'تم إيقاف هذا الحساب. تواصل مع الدعم.', 403);
        }

        $token = $user->createToken($data['device_name'], ['*'], now()->addDays(30));

        return response()->json(['data' => [
            'user' => $user->only(['id', 'name', 'email', 'email_verified_at']),
            'token' => $token->plainTextToken,
        ]])->header('Cache-Control', 'no-store');
    }

    private function resolveUser(SocialIdentity $identity, ?string $requestedName): ?User
    {
        return DB::transaction(function () use ($identity, $requestedName): ?User {
            $link = SocialAccount::where('provider', $identity->provider)
                ->where('provider_user_id', $identity->subject)
                ->lockForUpdate()
                ->first();
            if ($link) {
                $link->forceFill(['last_used_at' => now()])->save();

                return $link->user;
            }

            // Only a provider-verified email may join or create an account.
            if (! $identity->emailVerified || $identity->email === null) {
                return null;
            }

            $user = User::where('email', $identity->email)->lockForUpdate()->first();
            if ($user) {
                if ($user->email_verified_at === null) {
                    // Someone may have registered this email without owning it.
                    // The real owner just proved it, so cut off the old password and sessions.
                    $user->forceFill([
                        'email_verified_at' => now(),
                        'password' => Str::random(64),
                        'remember_token' => Str::random(60),
                    ])->save();
                    $user->tokens()->delete();
                }
            } else {
                $user = new User([
                    'name' => $this->displayName($requestedName ?? $identity->name, $identity->email),
                    'email' => $identity->email,
                    'password' => Str::random(64),
                ]);
                $user->forceFill(['email_verified_at' => now()])->save();
            }

            SocialAccount::create([
                'user_id' => $user->id,
                'provider' => $identity->provider,
                'provider_user_id' => $identity->subject,
                'email' => $identity->email,
                'last_used_at' => now(),
            ]);

            return $user;
        });
    }

    private function displayName(?string $name, string $email): string
    {
        $name = trim((string) $name);

        return Str::limit($name !== '' ? $name : Str::before($email, '@'), 120, '');
    }

    private function failure(string $code, string $message, int $status): JsonResponse
    {
        return response()->json(['message' => $message, 'code' => $code], $status)->header('Cache-Control', 'no-store');
    }
}
