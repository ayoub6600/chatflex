<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use App\Domains\Ai\Streaming\ReplyStream;
use App\Domains\Teaching\DialectTeacher;

final class MockAiProvider implements AiProvider
{
    public function id(): string
    {
        return 'mock';
    }

    public function models(): array
    {
        return [
            [
                'id' => 'chatflex-balanced',
                'name' => 'ChatFlex Balanced',
                'provider' => 'mock',
                'description' => 'نموذج محلي لتطوير الواجهة واختبار رحلة المستخدم بدون تكلفة.',
                'capabilities' => ['text', 'vision', 'tools'],
                'relative_cost' => 'included',
            ],
            [
                'id' => 'chatflex-live-preview',
                'name' => 'ChatFlex Live Preview',
                'provider' => 'mock',
                'description' => 'عنصر كتالوج تجريبي لمسار المحادثة الصوتية الفورية.',
                'capabilities' => ['realtimeVoice'],
                'relative_cost' => 'disabled',
            ],
        ];
    }

    public function respond(AiRequest $request): AiResult
    {
        if (str_contains($request->message, '؟؟')) {
            return new AiResult(
                text: DialectTeacher::ESCALATE_MARKER.' رد تجريبي: الرسالة فيها «؟؟» فاعتبرناها غير مفهومة.',
                model: $request->model ?? 'chatflex-balanced',
                usage: ['billable' => false],
            );
        }
        if (is_array($request->context['image'] ?? null)) {
            return new AiResult(text: 'رد تجريبي محلي: شفت الصورة ('.$request->context['image']['mime'].'). '.$request->message,
                model: $request->model ?? 'chatflex-balanced', usage: ['billable' => false]);
        }
        $lesson = $request->context['lessons'][0]['guidance'] ?? null;
        $opening = match ($request->context['mood'] ?? 'neutral') {
            'sad' => 'سلامتك، ربي يصبرك. ',
            'happy' => 'مبروك، ربي يتمم بخير! ',
            'angry', 'worried' => 'فاهمك، خلينا نحلوها بهدوء. ',
            'abusive' => 'خلينا نحكوا باحترام ونقدر نعاونك. ',
            default => '',
        };

        $text = $opening.(is_string($lesson) ? 'رد تجريبي محلي يستعمل درس المالك: '.$lesson : 'رد تجريبي محلي: '.$request->message);
        foreach (preg_split('/(?<= )/u', $text) ?: [] as $word) {
            app(ReplyStream::class)->delta($word);
        }

        return new AiResult(
            text: $opening.(is_string($lesson) ? 'رد تجريبي محلي يستعمل درس المالك: '.$lesson : 'رد تجريبي محلي: '.$request->message),
            model: $request->model ?? 'chatflex-balanced',
            usage: ['billable' => false],
        );
    }
}
