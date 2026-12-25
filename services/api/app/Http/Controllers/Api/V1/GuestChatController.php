<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\ProviderFactory;
use App\Domains\Ai\ReplyLanguage;
use App\Domains\Safety\ContentSafety;
use App\Domains\Teaching\DialectTeacher;
use App\Domains\Teaching\EmotionReader;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Throwable;

/**
 * A visitor chats before signing up, answered like a free signed-in customer (with the same
 * fallback when the free model fails, so an App Store reviewer never sees «busy»), nothing saved, the
 * phone sends the last few lines for context. It still answers with everything the owner
 * taught (dialect lessons, rules, knowledge). Limited per phone and per day for everyone.
 */
class GuestChatController extends Controller
{
    private const GUEST_NOTE = "\nالشخص هذا زائر ما سجّلش حساب. جاوبه عادي وبدفا. لو طلب صور أو ملفات أو صوت أو حاجة متقدمة، "
        ."قوله بلطف إنه يقدر يسجّل دخول من فوق باش يجربها. ما تطلبش منه بيانات شخصية.\n";

    public function __invoke(Request $request, AiProvider $provider, AiRuntime $runtime, ProviderFactory $factory, DialectTeacher $teacher, EmotionReader $emotions): JsonResponse
    {
        $data = $request->validate([
            'content' => ['required', 'string', 'max:1000'],
            'history' => ['sometimes', 'array', 'max:10'],
            'history.*.role' => ['required', 'string', 'in:user,assistant'],
            'history.*.content' => ['required', 'string', 'max:2000'],
        ]);
        // The same provider a free signed-in customer gets, with its fallback; only a mock setup falls back to the free key.
        $live = $factory->forCustomer($provider, $runtime->snapshot(), null);
        if ($live->id() === 'mock' && $factory->configured('openrouter_free')) {
            $live = $factory->single('openrouter_free', $runtime->snapshot());
        }
        if (! config('chatflex.guest.enabled') || $live->id() === 'mock') {
            return response()->json(['code' => 'guest_unavailable', 'message' => 'Sign in to chat.'], 503);
        }
        $today = 'guest-chat:'.now('UTC')->toDateString();
        Cache::add($today, 0, now()->addDays(2));
        if (Cache::increment($today) > (int) config('chatflex.guest.daily_limit')) {
            return response()->json(['code' => 'guest_busy', 'message' => 'Sign in to keep chatting.'], 429);
        }
        // App Store 1.2: the same content rules as a signed-in customer, before any model is asked.
        $safety = app(ContentSafety::class);
        if (($blocked = $safety->text($data['content'], 'chat')) !== null) {
            $safety->record(null, 'guest', $blocked, $data['content']);

            return response()->json(['data' => ['reply' => ContentSafety::message($blocked, $data['content']), 'mood' => 'neutral']])->header('Cache-Control', 'no-store');
        }
        $mood = $emotions->read($data['content']);
        $lessons = $teacher->relevantLessons($data['content']);
        try {
            $result = $live->respond(new AiRequest(message: $data['content'], context: [
                'messages' => array_map(fn ($line) => ['role' => $line['role'], 'content' => $line['content']], $data['history'] ?? []),
                'lessons' => $lessons, 'mood' => $mood, 'unpaid' => true,
                'system' => $teacher->instructions($lessons, [], $emotions->guidance($mood), $teacher->rules(), knowledge: $teacher->knowledge()).self::GUEST_NOTE.ContentSafety::INSTRUCTION,
                'system_tail' => ReplyLanguage::isEnglish($data['content']) ? ReplyLanguage::ENGLISH_INSTRUCTION : null,
            ]));
        } catch (Throwable) {
            return response()->json(['code' => 'guest_failed', 'message' => 'Try again in a moment.'], 503);
        }
        $reply = $teacher->interpret($result->text);
        // Nothing is saved for a visitor, so a question for the owner could never be answered: ask them instead.
        $text = $reply['escalate'] ? 'ما فهمتكش مزبوط 😅 تقدر توضحلي شوية شن تقصد؟' : $reply['text'];
        if (($slipped = ContentSafety::local($text, 'chat')) !== null) {
            $safety->record(null, 'reply', $slipped, mb_substr($text, 0, 300));
            $text = ContentSafety::message($slipped, $data['content']);
        }

        return response()->json(['data' => ['reply' => $text, 'mood' => $mood]])->header('Cache-Control', 'no-store');
    }
}
