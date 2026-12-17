<?php

namespace App\Http\Controllers;

use App\Domains\Identity\SocialIdentityVerifier;
use App\Models\SocialAccount;
use App\Models\User;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\RequestException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class AdminSessionController extends Controller
{
    public function csrf(Request $request)
    {
        return response()->json(['csrf_token' => $request->session()->token()])->header('Cache-Control', 'no-store');
    }

    public function login(Request $request)
    {
        $data = $request->validate(['email' => ['required', 'email', 'max:255'], 'password' => ['required', 'string', 'max:255']]);
        $credentials = ['email' => mb_strtolower(trim($data['email'])), 'password' => $data['password'], 'is_admin' => true];
        if (! Auth::guard('web')->attempt($credentials)) {
            throw ValidationException::withMessages(['email' => 'تعذّر الدخول. تحقق من الحساب وصلاحيته.']);
        }

        return $this->startSession($request, 'session.login');
    }

    /**
     * "Sign in with Google" for the owner console. Only an existing admin account
     * whose Google identity is already linked, or whose email Google verified, gets in.
     * It never creates accounts and never grants admin.
     */
    public function google(Request $request, SocialIdentityVerifier $verifier)
    {
        $data = $request->validate(['id_token' => ['required', 'string', 'max:8192']]);
        $denied = fn () => ValidationException::withMessages(['id_token' => 'هذا الحساب في جوجل ما عندهش صلاحية الإدارة.']);
        if (! SocialIdentityVerifier::enabled('google')) {
            throw ValidationException::withMessages(['id_token' => 'الدخول بجوجل مش مفعّل على السيرفر.']);
        }
        try {
            $identity = $verifier->verify('google', $data['id_token']);
        } catch (ConnectionException|RequestException|\UnexpectedValueException|\DomainException|\InvalidArgumentException) {
            throw $denied();
        }

        $user = SocialAccount::where('provider', 'google')->where('provider_user_id', $identity->subject)->first()?->user;
        if (! $user && $identity->emailVerified && $identity->email !== null) {
            $user = User::where('email', $identity->email)->first();
        }
        if (! $user || ! $user->is_admin || $user->suspended_at !== null) {
            throw $denied();
        }
        if (! SocialAccount::where('provider', 'google')->where('provider_user_id', $identity->subject)->exists()) {
            SocialAccount::create([
                'user_id' => $user->id, 'provider' => 'google', 'provider_user_id' => $identity->subject,
                'email' => $identity->email, 'last_used_at' => now(),
            ]);
        }

        Auth::guard('web')->login($user);

        return $this->startSession($request, 'session.login_google');
    }

    private function startSession(Request $request, string $event)
    {
        $request->session()->regenerate();
        $request->session()->put('password_hash_web', Auth::guard('web')->hashPasswordForCookie(Auth::guard('web')->user()->getAuthPassword()));
        DB::table('admin_audit_events')->insert(['user_id' => Auth::id(), 'event' => $event, 'created_at' => now()]);

        return $this->me($request);
    }

    public function me(Request $request)
    {
        return response()->json(['data' => Auth::guard('web')->user()->only(['id', 'name', 'email'])])->header('Cache-Control', 'no-store');
    }

    public function logout(Request $request)
    {
        DB::table('admin_audit_events')->insert(['user_id' => Auth::id(), 'event' => 'session.logout', 'created_at' => now()]);
        Auth::guard('web')->logout();
        $request->session()->invalidate();
        $request->session()->regenerateToken();

        return response()->json(['message' => 'تم تسجيل الخروج.'])->header('Cache-Control', 'no-store');
    }
}
