<?php

namespace App\Http\Controllers;

use App\Domains\Ai\AiRuntime;
use App\Domains\Identity\AccountMail;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class AdminAiSettingsController extends Controller
{
    public function show(AiRuntime $runtime): JsonResponse
    {
        $data = $runtime->snapshot();
        $data['free_key_configured'] = is_string(config('chatflex.openrouter_free.api_key')) && trim(config('chatflex.openrouter_free.api_key')) !== '';
        $data['deepseek_key_configured'] = filled(config('chatflex.deepseek.api_key'));
        $data['fallbacks'] = array_values(array_filter(array_map('trim', explode(',', (string) config('chatflex.ai_fallbacks', '')))));
        $data['live_activation_allowed'] = (bool) config('chatflex.allow_admin_live_activation', false);
        $data['platform_attempts_today'] = $data['storage_ready'] ? $runtime->attempts('platform', 0) : 0;
        $data['mail_ready'] = AccountMail::available();

        return response()->json(['data' => $data])->header('Cache-Control', 'no-store');
    }

    public function update(Request $request, AiRuntime $runtime): JsonResponse
    {
        $allowed = ['provider', 'free_model', 'max_output_tokens', 'platform_daily_limit', 'account_daily_limit', 'revision', '_token'];
        if (array_diff(array_keys($request->all()), $allowed)) {
            throw ValidationException::withMessages(['settings' => 'Unexpected settings field.']);
        }
        $data = $request->validate([
            'provider' => ['required', 'in:mock,openrouter_free,deepseek'],
            'free_model' => ['required', 'string', 'max:160', 'regex:/^[a-zA-Z0-9][a-zA-Z0-9._:\/-]*$/'],
            'max_output_tokens' => ['required', 'integer', 'min:1', 'max:2048'],
            'platform_daily_limit' => ['required', 'integer', 'min:1', 'max:20000'],
            'account_daily_limit' => ['required', 'integer', 'min:1', 'max:100', 'lte:platform_daily_limit'],
            'revision' => ['required', 'integer', 'min:1'],
        ]);
        if ($data['free_model'] !== 'openrouter/free' && ! str_ends_with($data['free_model'], ':free')) {
            throw ValidationException::withMessages(['free_model' => 'An explicitly free model is required.']);
        }
        if ($data['provider'] === 'openrouter_free' && (! config('chatflex.allow_admin_live_activation') || ! filled(config('chatflex.openrouter_free.api_key')))) {
            throw ValidationException::withMessages(['provider' => 'Live activation requires a server key and explicit server authorization.']);
        }
        if ($data['provider'] === 'deepseek' && (! config('chatflex.allow_admin_live_activation') || ! filled(config('chatflex.deepseek.api_key')))) {
            throw ValidationException::withMessages(['provider' => 'Live activation requires a server key and explicit server authorization.']);
        }
        $updated = DB::transaction(function () use ($data): bool {
            $current = DB::table('ai_runtime_settings')->where('id', 1)->lockForUpdate()->first();
            abort_unless($current, 503);
            if ((int) $current->revision !== (int) $data['revision']) {
                return false;
            }
            $changes = [
                'provider_override' => $data['provider'], 'free_model' => $data['free_model'],
                'max_output_tokens' => $data['max_output_tokens'], 'platform_daily_limit' => $data['platform_daily_limit'],
                'account_daily_limit' => $data['account_daily_limit'], 'revision' => $data['revision'] + 1,
                'updated_by' => Auth::guard('web')->id(), 'updated_at' => now(),
            ];
            DB::table('ai_runtime_settings')->where('id', 1)->update($changes);
            DB::table('admin_audit_events')->insert([
                'user_id' => Auth::guard('web')->id(), 'event' => 'ai.settings.updated', 'created_at' => now(),
                'details' => json_encode(array_diff_key($changes, array_flip(['updated_by', 'updated_at']))),
            ]);

            return true;
        });
        if (! $updated) {
            return response()->json(['code' => 'settings_conflict'], 409)->header('Cache-Control', 'no-store');
        }

        return $this->show($runtime);
    }
}
