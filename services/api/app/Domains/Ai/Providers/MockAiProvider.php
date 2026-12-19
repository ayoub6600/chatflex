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
        // «طلبات ما تنفذتش» locally: «!!» asks for something it can't do, until the owner teaches it.
        if (str_contains($request->message, '!!') && ! str_contains((string) ($request->context['system'] ?? ''), '«طلب تجريبي»')) {
            return new AiResult(text: "رد تجريبي: هذي ما نقدرش نديرها توا.\n[[CANT: طلب تجريبي | ما عنديش الأداة]]",
                model: $request->model ?? 'chatflex-balanced', usage: ['billable' => false]);
        }
        // Study mode works locally too: a small sample exam or summary.
        if (($request->context['study'] ?? null) === 'quiz') {
            return new AiResult(text: implode("\n", [
                '{"q":"كم يساوي 3 × 4؟","choices":["7","12","34","1"],"answer":1,"explain":"3 مضروبة في 4 تساوي 12."}',
                '{"q":"الماء يغلي عند 100 درجة مئوية عند مستوى سطح البحر.","choices":["صح","غلط"],"answer":0,"explain":"صح، عند الضغط الجوي العادي."}',
                '{"q":"عاصمة ليبيا هي:","choices":["بنغازي","مصراتة","طرابلس","سبها"],"answer":2,"explain":"طرابلس هي العاصمة."}',
                '{"q":"وحدة قياس القوة هي:","choices":["الجول","النيوتن","الواط","الباسكال"],"answer":1,"explain":"القوة تقاس بالنيوتن."}',
                '{"q":"الجذر التربيعي لـ 81 هو:","choices":["8","9","7","81"],"answer":1,"explain":"9 × 9 = 81."}',
            ]), model: 'chatflex-balanced', usage: ['billable' => false]);
        }
        if (($request->context['study'] ?? null) === 'marking') {
            return new AiResult(text: "SCORE: 7\nVERDICT: الفكرة صح لكن فيه غلطة في الحساب.\nSTEP: ✅ نقل الحد الثابت صح\nSTEP: ❌ قسمت على 3 بدل 2\nSOLUTION: 2x + 3 = 7\nSOLUTION: 2x = 4\nSOLUTION: x = 2\nTIP: راجع القسمة في آخر خطوة.",
                model: 'chatflex-balanced', usage: ['billable' => false]);
        }
        if (($request->context['study'] ?? null) === 'bank') {
            return new AiResult(text: "Q: أوجد قيمة x إذا كان 2x + 3 = 7 (5 درجات)\nQ: عرّف السرعة واذكر وحدتها.\nQ: اكتب قانون نيوتن الثاني ووضّح رموزه.",
                model: 'chatflex-balanced', usage: ['billable' => false]);
        }
        if (($request->context['study'] ?? null) === 'plan') {
            return new AiResult(text: "LESSON: math | المتتابعات\nLESSON: math | النهايات\nLESSON: math | التفاضل\nLESSON: physics | الحركة\nLESSON: physics | القوى",
                model: 'chatflex-balanced', usage: ['billable' => false]);
        }
        // «مصاريفي» locally: a sample supermarket receipt.
        if (($request->context['expense'] ?? null) === 'receipt') {
            return new AiResult(text: "MERCHANT: سوق الفرجاني\nDATE: -\nCURRENCY: LYD\nTOTAL: 37.500\nTOTAL_LYD: -\nCATEGORY: food\nITEM: حليب || 6.500\nITEM: خبز || 1\nITEM: دجاج || 30",
                model: 'chatflex-balanced', usage: ['billable' => false]);
        }
        if (($request->context['study'] ?? null) === 'summary') {
            return new AiResult(text: "TITLE: درس تجريبي\nSUMMARY: ملخص تجريبي محلي للدرس.\nPOINT: أول نقطة مهمة\nPOINT: ثاني نقطة مهمة\nTERM: السرعة = المسافة مقسومة على الزمن\nCARD: شن وحدة السرعة؟ || متر في الثانية\nTIP: ركّز على القوانين.",
                model: 'chatflex-balanced', usage: ['billable' => false]);
        }
        if (is_array($request->context['images'] ?? null)) {
            return new AiResult(text: 'رد تجريبي محلي: قريت '.count($request->context['images']).' صفحات. القانون: السرعة = المسافة ÷ الزمن، ووحدتها متر في الثانية.',
                model: $request->model ?? 'chatflex-balanced', usage: ['billable' => false]);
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
