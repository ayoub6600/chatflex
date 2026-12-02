<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Identity\AccountMail;
use App\Http\Controllers\Controller;
use App\Models\User;
use App\Notifications\AccountEmailVerification;
use App\Notifications\AccountPasswordReset;
use Illuminate\Auth\Events\PasswordReset;
use Illuminate\Auth\Events\Verified;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Password;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;

class AccountRecoveryController extends Controller
{
    public function forgot(Request $request): JsonResponse
    {
        $data = $request->validate([
            'email' => ['required', 'email', 'max:255'],
            'locale' => ['sometimes', 'in:ar,en'],
        ]);
        $this->requireMail();
        $email = mb_strtolower(trim($data['email']));
        try {
            Password::broker('users')->sendResetLink(['email' => $email], function (User $user, string $token) use ($data): void {
                $user->notify((new AccountPasswordReset($token))->locale($data['locale'] ?? 'ar'));
            });
        } catch (\Throwable) {
            // Do not expose account existence or log a token/recipient on dispatch failure.
            Log::warning('Account recovery notification could not be queued.');
        }

        return response()->json(['data' => ['status' => 'recovery_requested']], 202)->header('Cache-Control', 'no-store');
    }

    public function reset(Request $request): JsonResponse
    {
        $data = $request->validate([
            'email' => ['required', 'email', 'max:255'],
            'token' => ['required', 'string', 'max:256'],
            'password' => ['required', 'string', 'min:12', 'max:255', 'confirmed'],
        ]);
        $data['email'] = mb_strtolower(trim($data['email']));
        $status = DB::transaction(function () use ($data): string {
            DB::table(config('auth.passwords.users.table'))->where('email', $data['email'])->lockForUpdate()->first();

            return Password::broker('users')->reset($data, function (User $user, string $password): void {
                $user->forceFill(['password' => $password, 'remember_token' => Str::random(60)])->save();
                $user->tokens()->delete();
                if (config('session.driver') === 'database') {
                    DB::connection(config('session.connection'))->table(config('session.table'))->where('user_id', $user->id)->delete();
                }
                event(new PasswordReset($user));
            });
        });
        if ($status !== Password::PASSWORD_RESET) {
            return response()->json(['code' => 'invalid_recovery_link'], 422)->header('Cache-Control', 'no-store');
        }

        return response()->json(['data' => ['status' => 'password_reset']])->header('Cache-Control', 'no-store');
    }

    public function resend(Request $request): JsonResponse
    {
        $data = $request->validate(['locale' => ['sometimes', 'in:ar,en']]);
        $this->requireMail();
        $user = $request->user();
        $key = 'account-verification:'.$user->getKey();
        if (! $user->hasVerifiedEmail() && ! RateLimiter::tooManyAttempts($key, 1)) {
            RateLimiter::hit($key, 60);
            try {
                $user->notify((new AccountEmailVerification)->locale($data['locale'] ?? 'ar'));
            } catch (\Throwable) {
                Log::warning('Account verification notification could not be queued.');
            }
        }

        return response()->json(['data' => ['status' => 'verification_requested']], 202)->header('Cache-Control', 'no-store');
    }

    public function verify(Request $request, int $id, string $hash): JsonResponse
    {
        DB::transaction(function () use ($id, $hash): void {
            $locked = User::whereKey($id)->lockForUpdate()->firstOrFail();
            abort_unless(hash_equals(sha1($locked->getEmailForVerification()), $hash), 403);
            if (! $locked->hasVerifiedEmail() && $locked->markEmailAsVerified()) {
                event(new Verified($locked));
            }
        });

        return response()->json(['data' => ['status' => 'email_verified']])->header('Cache-Control', 'no-store');
    }

    private function requireMail(): void
    {
        abort_unless(AccountMail::available(), 503, 'Account email delivery is not configured.');
    }
}
