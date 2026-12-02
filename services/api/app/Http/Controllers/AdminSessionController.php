<?php

namespace App\Http\Controllers;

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
        $request->session()->regenerate();
        $request->session()->put('password_hash_web', Auth::guard('web')->hashPasswordForCookie(Auth::guard('web')->user()->getAuthPassword()));
        DB::table('admin_audit_events')->insert(['user_id' => Auth::id(), 'event' => 'session.login', 'created_at' => now()]);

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
