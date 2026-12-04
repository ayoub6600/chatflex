<?php

namespace App\Http\Controllers\Console;

use App\Domains\Ai\AiRuntime;
use App\Domains\Identity\AccountMail;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\Rules\Password as PasswordRule;
use Illuminate\Validation\ValidationException;

/** Console settings: server status (no secrets), admin accounts and the owner's own password. */
class SystemController extends ConsoleController
{
    public function show(AiRuntime $runtime): JsonResponse
    {
        $database = true;
        try {
            DB::select('SELECT 1');
        } catch (\Throwable) {
            $database = false;
        }

        return $this->json(['data' => [
            'environment' => app()->environment(),
            'release' => str_contains(base_path(), '/releases/') ? basename(base_path()) : null,
            'php' => PHP_VERSION,
            'laravel' => app()->version(),
            'database' => $database,
            'mail_ready' => AccountMail::available(),
            'plans_enforced' => (bool) config('chatflex.plans_enforced', false),
            'ai_provider' => $runtime->snapshot()['provider'],
            'ai_fallbacks' => array_values(array_filter(array_map('trim', explode(',', (string) config('chatflex.ai_fallbacks', ''))))),
            'keys' => [
                'openrouter' => filled(config('chatflex.openrouter_free.api_key')),
                'deepseek' => filled(config('chatflex.deepseek.api_key')),
                'bedrock' => filled(config('chatflex.bedrock.api_key')),
                'openai' => filled(config('chatflex.openai.api_key')),
            ],
            'features' => array_map(fn ($value) => (bool) $value, (array) config('chatflex.features', [])),
            'admins' => DB::table('users')->where('is_admin', true)->orderBy('id')->get(['id', 'name', 'email'])
                ->map(fn ($row) => ['id' => (int) $row->id, 'name' => $row->name, 'email' => $row->email])->all(),
            'server_time' => now()->toIso8601String(),
        ]]);
    }

    public function updateProfile(Request $request): JsonResponse
    {
        $data = $request->validate(['name' => ['required', 'string', 'max:120']]);
        $user = Auth::guard('web')->user();
        $user->forceFill(['name' => $data['name']])->save();
        $this->audit('account.profile.updated');

        return $this->json(['data' => $user->only(['id', 'name', 'email'])]);
    }

    /** Changes the signed-in owner's password after checking the current one, and signs out other sessions. */
    public function changePassword(Request $request): JsonResponse
    {
        $data = $request->validate([
            'current_password' => ['required', 'string', 'max:255'],
            'password' => ['required', 'string', 'max:255', 'confirmed', PasswordRule::min(12)],
        ]);
        $user = Auth::guard('web')->user();
        if (! Hash::check($data['current_password'], $user->password)) {
            throw ValidationException::withMessages(['current_password' => 'كلمة المرور الحالية غير صحيحة.']);
        }
        DB::transaction(function () use ($user, $data) {
            $user->forceFill(['password' => $data['password']])->save();
            $user->tokens()->delete();
            $this->audit('account.password.changed');
        });
        Auth::guard('web')->logoutOtherDevices($data['password']);
        $request->session()->put('password_hash_web', Auth::guard('web')->hashPasswordForCookie($user->fresh()->getAuthPassword()));

        return $this->json(['data' => ['changed' => true]]);
    }
}
