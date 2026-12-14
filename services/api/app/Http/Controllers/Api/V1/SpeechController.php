<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Ai\Speech\AzureSpeech;
use App\Domains\Ai\Speech\ChatterboxSpeech;
use App\Domains\Ai\Speech\GeminiSpeech;
use App\Domains\Ai\Speech\Pronouncer;
use App\Domains\Ai\Speech\SpeechFactory;
use App\Domains\Ai\Speech\SpeechSynthesizer;
use App\Domains\Ai\Speech\SpeechTone;
use App\Domains\Ai\Speech\VoiceAllowance;
use App\Domains\Teaching\LibyanDialect;
use App\Http\Controllers\Controller;
use App\Models\Conversation;
use App\Models\Message;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Storage;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpFoundation\Response;

class SpeechController extends Controller
{
    public const MAX_CHARACTERS = 1600;

    /** The opening sentence of a voice reply, read before the rest is written. */
    public const PREVIEW_CHARACTERS = 240;

    /** One story part stays well under a TTS call's ~80 seconds of audio. */
    public const STORY_PART_CHARACTERS = 650;

    public function configuration(Request $request, SpeechFactory $factory, VoiceAllowance $allowance): JsonResponse
    {
        $speech = $this->speech($factory, $allowance->tier($request->user()));
        $summary = $allowance->summary($request->user());
        // "Reduced" means the phone's voice; a free hosted voice for everyone isn't reduced.
        $summary['reduced'] = $summary['reduced'] && $speech === null;

        return response()->json(['data' => [
            'available' => $speech !== null,
            'provider' => match (true) {
                $speech instanceof ChatterboxSpeech => 'chatterbox',
                $speech instanceof GeminiSpeech => 'gemini',
                $speech instanceof AzureSpeech => 'azure',
                default => null,
            },
            'voice' => $speech?->voice(),
            'tier' => $speech === null ? null : $allowance->tier($request->user()),
            'consent_version' => 1, 'max_characters' => self::MAX_CHARACTERS,
            'greeting' => $this->greetingText(),
            'account_daily_limit' => (int) config('chatflex.speech.account_daily_limit'),
            'cache_minutes' => 15,
            'allowance' => $summary,
        ]])->header('Cache-Control', 'no-store');
    }

    /** The opening line is the same for everyone, so it is rendered once and kept on disk. */
    public function greeting(Request $request, SpeechFactory $factory, Pronouncer $pronouncer, VoiceAllowance $allowance): Response
    {
        $speech = $this->speech($factory, $allowance->tier($request->user()));
        if ($speech === null) {
            return $this->error('speech_unavailable', 503);
        }
        $text = $this->greetingText();
        $path = 'speech/greeting-'.hash('sha256', $speech->profile()."\n".$pronouncer->version()."\n".$text).'.wav';
        $disk = Storage::disk('local');
        if (! $disk->exists($path)) {
            $lock = Cache::lock('speech-greeting', 100);
            try {
                $lock->block(95);
                if (! $disk->exists($path)) {
                    $disk->put($path, $speech->render($pronouncer->apply($text), 'happy'));
                }
            } catch (\Throwable) {
                return $this->error('speech_failed', 503);
            } finally {
                $lock->release();
            }
        }

        return response($disk->get($path), 200, [
            'Content-Type' => $speech->mimeType(), 'Cache-Control' => 'private, max-age=86400',
            'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    public function render(Request $request, int $conversation, int $message, SpeechFactory $factory, Pronouncer $pronouncer, VoiceAllowance $allowance): Response
    {
        $owned = Conversation::where('user_id', $request->user()->id)->whereNull('hidden_at')->findOrFail($conversation);
        $reply = Message::where('conversation_id', $owned->id)->where('role', 'assistant')->findOrFail($message);
        if (array_diff(array_keys($request->all()), ['consent_version', 'after'])) {
            throw ValidationException::withMessages(['speech' => 'Unexpected speech field.']);
        }
        $request->validate(['consent_version' => ['required', 'integer', 'in:1'], 'after' => ['sometimes', 'string', 'max:'.self::PREVIEW_CHARACTERS]]);
        $speech = $this->speech($factory, $allowance->tier($request->user()));
        if ($speech === null) {
            return $this->error('speech_unavailable', 503);
        }
        if (mb_strlen($reply->content) > self::MAX_CHARACTERS) {
            return $this->error('speech_text_too_long', 422);
        }
        // The app already played the opening sentence (preview) while the reply was still
        // being written; only the rest is read now. The opening must really be the reply's.
        $spoken = $this->spoken($reply->content);
        // Streamed text hasn't had the last dialect pass yet; the saved reply has.
        $after = $request->has('after') ? $this->spoken(LibyanDialect::fix((string) $request->input('after'))) : '';
        if ($after !== '') {
            if (! str_starts_with($spoken, $after)) {
                return $this->error('speech_content_changed', 409);
            }
            $spoken = trim(mb_substr($spoken, mb_strlen($after)));
            if ($spoken === '') {
                return response()->noContent()->header('Cache-Control', 'no-store');
            }
        }
        $hash = hash('sha256', $after === '' ? $reply->content : $reply->content."\n#after:".$after);
        $profile = $speech->profile().'+p'.$pronouncer->version();
        try {
            [$render, $fresh] = DB::transaction(function () use ($reply, $request, $hash, $profile): array {
                $lock = DB::table('speech_budget_lock')->where('id', 1)->lockForUpdate()->first();
                if (! $lock) {
                    throw new AiAdmissionDenied('speech_unavailable', 503);
                }
                $existing = DB::table('speech_renders')->where('message_id', $reply->id)->first();
                if ($existing) {
                    return [$existing, false];
                }
                if (DB::table('speech_renders')->where('status', 'pending')->where('updated_at', '>', now()->subMinute())->count() >= 5) {
                    throw new AiAdmissionDenied('speech_busy', 429);
                }
                $day = now('UTC')->toDateString();
                foreach ([['platform', 0, (int) config('chatflex.speech.platform_daily_limit')], ['account', $request->user()->id, (int) config('chatflex.speech.account_daily_limit')]] as [$scope, $id, $limit]) {
                    DB::table('speech_daily_attempts')->insertOrIgnore(['day' => $day, 'scope' => $scope, 'scope_id' => $id, 'attempts' => 0]);
                    $updated = DB::table('speech_daily_attempts')->where('day', $day)->where('scope', $scope)->where('scope_id', $id)
                        ->where('attempts', '<', max(0, min(100000, $limit)))->increment('attempts');
                    if ($updated !== 1) {
                        throw new AiAdmissionDenied('speech_'.$scope.'_limit', 429);
                    }
                }
                $id = DB::table('speech_renders')->insertGetId([
                    'message_id' => $reply->id, 'user_id' => $request->user()->id,
                    'profile' => $profile, 'content_hash' => $hash, 'status' => 'pending',
                    'consent_version' => 1, 'expires_at' => now()->addMinutes(15), 'created_at' => now(), 'updated_at' => now(),
                ]);

                return [DB::table('speech_renders')->find($id), true];
            });
        } catch (AiAdmissionDenied $denied) {
            $response = $this->error($denied->reason, $denied->status);
            if ($denied->status === 429) {
                $response->headers->set('Retry-After', $denied->reason === 'speech_busy' ? '5' : (string) max(1, (int) ceil(now('UTC')->diffInSeconds(now('UTC')->startOfDay()->addDay(), absolute: true))));
            }

            return $response;
        }
        if ($render->profile !== $profile || $render->content_hash !== $hash) {
            return $this->error('speech_content_changed', 409);
        }
        if (! $fresh) {
            if ($render->status !== 'completed') {
                return $this->error('speech_'.$render->status, 409);
            }
            if (now()->greaterThanOrEqualTo($render->expires_at) || ! $render->audio_ciphertext) {
                return $this->error('speech_expired', 410);
            }
            try {
                $audio = Crypt::decryptString($render->audio_ciphertext);
            } catch (\Throwable) {
                return $this->error('speech_cache_unavailable', 503);
            }
        } else {
            try {
                $audio = $speech->render($pronouncer->apply($spoken), SpeechTone::guess($reply->content));
                DB::table('speech_renders')->where('id', $render->id)->update([
                    'status' => 'completed', 'audio_ciphertext' => Crypt::encryptString($audio),
                    'expires_at' => now()->addMinutes(15), 'updated_at' => now(),
                ]);
            } catch (\Throwable) {
                DB::table('speech_renders')->where('id', $render->id)->where('status', 'pending')->update(['status' => 'failed', 'updated_at' => now()]);

                return $this->error('speech_failed', 503);
            }
        }

        return response($audio, 200, [
            'Content-Type' => $speech->mimeType(), 'Cache-Control' => 'no-store, private',
            'X-Content-Type-Options' => 'nosniff', 'X-Chatflex-Speech-Replayed' => $fresh ? 'false' : 'true',
        ]);
    }

    /**
     * Reads the opening sentence of a voice reply that is still being written, so the voice
     * starts talking at the first sentence instead of waiting for the whole answer. The text
     * isn't saved yet, so it is short, only for the person's own conversation, never cached,
     * and counts against its own daily allowance and the platform's.
     */
    public function preview(Request $request, int $conversation, SpeechFactory $factory, Pronouncer $pronouncer, VoiceAllowance $allowance): Response
    {
        Conversation::where('user_id', $request->user()->id)->whereNull('hidden_at')->findOrFail($conversation);
        if (array_diff(array_keys($request->all()), ['consent_version', 'text'])) {
            throw ValidationException::withMessages(['speech' => 'Unexpected speech field.']);
        }
        $request->validate(['consent_version' => ['required', 'integer', 'in:1'], 'text' => ['required', 'string', 'max:'.self::PREVIEW_CHARACTERS]]);
        $text = $this->spoken(LibyanDialect::fix((string) $request->input('text')));
        if ($text === '') {
            return response()->noContent()->header('Cache-Control', 'no-store');
        }
        $speech = $this->speech($factory, $allowance->tier($request->user()));
        if ($speech === null) {
            return $this->error('speech_unavailable', 503);
        }
        $denied = $this->admit($request->user()->id, 'preview');
        if ($denied !== null) {
            return $denied;
        }
        try {
            $audio = $speech->render($pronouncer->apply($text), SpeechTone::guess($text));
        } catch (\Throwable) {
            return $this->error('speech_failed', 503);
        }

        return response($audio, 200, [
            'Content-Type' => $speech->mimeType(), 'Cache-Control' => 'no-store, private',
            'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    /**
     * «قصص الأطفال»: a story is longer than one voice call can say, so it is read in
     * parts the app plays one after another. Each part is kept encrypted for 15 minutes
     * so replaying a story doesn't spend the free voice quota again.
     */
    public function storyPart(Request $request, int $conversation, int $message, int $part, SpeechFactory $factory, Pronouncer $pronouncer, VoiceAllowance $allowance): Response
    {
        $owned = Conversation::where('user_id', $request->user()->id)->whereNull('hidden_at')->findOrFail($conversation);
        $story = Message::where('conversation_id', $owned->id)->where('role', 'assistant')->findOrFail($message);
        if (array_diff(array_keys($request->all()), ['consent_version'])) {
            throw ValidationException::withMessages(['speech' => 'Unexpected speech field.']);
        }
        $request->validate(['consent_version' => ['required', 'integer', 'in:1']]);
        $speech = $this->speech($factory, $allowance->tier($request->user()));
        if ($speech === null) {
            return $this->error('speech_unavailable', 503);
        }
        if (mb_strlen($story->content) > self::MAX_CHARACTERS) {
            return $this->error('speech_text_too_long', 422);
        }
        // The title and each paragraph end with a pause, so the voice doesn't run them together.
        $paced = preg_replace('/(?<![.!?؟…،:])[ \t]*\n/u', ".\n", trim($story->content)) ?? $story->content;
        $parts = self::storyParts($this->spoken($paced));
        if ($part < 0 || $part >= count($parts)) {
            return $this->error('story_part_missing', 404);
        }
        $key = 'story-speech:'.$story->id.':'.$part.':'.hash('sha256', $speech->profile().'+p'.$pronouncer->version()."\n".$parts[$part]);
        $cached = Cache::get($key);
        if (is_string($cached)) {
            try {
                $audio = Crypt::decryptString($cached);
            } catch (\Throwable) {
                $audio = null;
            }
        }
        $fresh = ! isset($audio);
        if ($fresh) {
            $denied = $this->admit($request->user()->id);
            if ($denied !== null) {
                return $denied;
            }
            try {
                $audio = $speech->render($pronouncer->apply($parts[$part]), 'story');
            } catch (\Throwable) {
                return $this->error('speech_failed', 503);
            }
            Cache::put($key, Crypt::encryptString($audio), now()->addMinutes(15));
        }

        return response($audio, 200, [
            'Content-Type' => $speech->mimeType(), 'Cache-Control' => 'no-store, private',
            'X-Content-Type-Options' => 'nosniff', 'X-Chatflex-Speech-Replayed' => $fresh ? 'false' : 'true',
            'X-Chatflex-Story-Parts' => (string) count($parts),
        ]);
    }

    /**
     * Splits story text at sentence ends into parts of at most STORY_PART_CHARACTERS.
     *
     * @return list<string>
     */
    public static function storyParts(string $text): array
    {
        $sentences = preg_split('/(?<=[.!?؟…])\s+/u', trim($text), -1, PREG_SPLIT_NO_EMPTY) ?: [];
        $parts = [];
        $current = '';
        foreach ($sentences as $sentence) {
            // A run-on sentence longer than a part is cut at a space.
            while (mb_strlen($sentence) > self::STORY_PART_CHARACTERS) {
                $cut = mb_strrpos(mb_substr($sentence, 0, self::STORY_PART_CHARACTERS), ' ') ?: self::STORY_PART_CHARACTERS;
                if ($current !== '') {
                    $parts[] = $current;
                    $current = '';
                }
                $parts[] = trim(mb_substr($sentence, 0, $cut));
                $sentence = trim(mb_substr($sentence, $cut));
            }
            if ($current !== '' && mb_strlen($current) + 1 + mb_strlen($sentence) > self::STORY_PART_CHARACTERS) {
                $parts[] = $current;
                $current = '';
            }
            $current = $current === '' ? $sentence : $current.' '.$sentence;
        }
        if ($current !== '') {
            $parts[] = $current;
        }

        return $parts;
    }

    /** The same platform and per-account daily voice limits a reply uses. */
    private function admit(int $userId, string $scope = 'account'): ?JsonResponse
    {
        try {
            DB::transaction(function () use ($userId, $scope): void {
                if (! DB::table('speech_budget_lock')->where('id', 1)->lockForUpdate()->first()) {
                    throw new AiAdmissionDenied('speech_unavailable', 503);
                }
                $day = now('UTC')->toDateString();
                foreach ([['platform', 0, (int) config('chatflex.speech.platform_daily_limit')], [$scope, $userId, (int) config('chatflex.speech.account_daily_limit')]] as [$name, $id, $limit]) {
                    DB::table('speech_daily_attempts')->insertOrIgnore(['day' => $day, 'scope' => $name, 'scope_id' => $id, 'attempts' => 0]);
                    $updated = DB::table('speech_daily_attempts')->where('day', $day)->where('scope', $name)->where('scope_id', $id)
                        ->where('attempts', '<', max(0, min(100000, $limit)))->increment('attempts');
                    if ($updated !== 1) {
                        throw new AiAdmissionDenied('speech_'.$name.'_limit', 429);
                    }
                }
            });
        } catch (AiAdmissionDenied $denied) {
            $response = $this->error($denied->reason, $denied->status);
            if ($denied->status === 429) {
                $response->headers->set('Retry-After', (string) max(1, (int) ceil(now('UTC')->diffInSeconds(now('UTC')->startOfDay()->addDay(), absolute: true))));
            }

            return $response;
        }

        return null;
    }

    /** Markdown symbols and links read badly aloud. */
    private function spoken(string $text): string
    {
        // Pictures and notes for the app are seen, not read aloud.
        $text = preg_replace('/!\[[^\]]*\]\([^)]+\)|\[\[[^\]]*\]\]/u', '', $text) ?? $text;
        $text = preg_replace('/\[([^\]]+)\]\([^)]+\)/u', '$1', $text) ?? $text;
        $text = preg_replace('/https?:\/\/\S+/u', '', $text) ?? $text;
        $text = preg_replace('/^\s*>+/mu', '', $text) ?? $text;
        $text = preg_replace('/[*_#`|~]+/u', '', $text) ?? $text;

        return trim(preg_replace('/\s+/u', ' ', $text) ?? $text);
    }

    private function greetingText(): string
    {
        return mb_substr(trim((string) config('chatflex.speech.greeting')), 0, 300);
    }

    private function speech(SpeechFactory $factory, string $tier = 'standard'): ?SpeechSynthesizer
    {
        return Schema::hasTable('speech_renders') && Schema::hasTable('speech_budget_lock') ? $factory->make($tier) : null;
    }

    private function error(string $code, int $status): JsonResponse
    {
        return response()->json(['code' => $code], $status)->header('Cache-Control', 'no-store');
    }
}
