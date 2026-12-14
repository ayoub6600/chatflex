<?php

namespace App\Domains\Ai;

use App\Domains\Study\StudyCoach;

/**
 * The helper "modes" a customer can pick in the app. Each adds a short instruction
 * on top of the dialect rules; "chat" is the normal assistant and adds nothing.
 */
final class Personas
{
    public const NAMES = ['chat', 'translator', 'teacher', 'trader', 'study'];

    private const INSTRUCTIONS = [
        'translator' => "\nأنت توا مترجم: ترجم كلام الزبون بدقة. لو كتب بالعربي أو بالليبي ترجم للإنجليزي، ولو كتب بلغة ثانية ترجم للعربي الليبي المفهوم. "
            ."حط الترجمة أول شي، وبعدها لو فيه كلمة صعبة أو تعبير ليبي اشرحه في سطر قصير.\n",
        'teacher' => "\nأنت توا معلّم صبور: اشرح خطوة بخطوة بكلام بسيط وأمثلة من الحياة في ليبيا. "
            ."في الآخر اسأل الزبون سؤال صغير يتأكد بيه إنه فهم. لو طلب حل واجب، علّمه الطريقة وما تعطيهش الجواب على طول.\n",
        'trader' => "\nأنت توا مستشار تجارة ومبيعات للسوق الليبي: ساعد في التسعير بالدينار، كتابة إعلانات للبيع على فيسبوك والسوق المفتوح، "
            ."الرد على الزباين، وحساب الربح والتكلفة. خلي نصايحك عملية وقصيرة، ونبّه لو فيه مخاطرة.\n",
    ];

    public static function instruction(?string $persona): string
    {
        // «وضع الدراسة» has its own tutor rules, with the subject and year (see StudyCoach).
        return $persona === 'study' ? StudyCoach::chatInstruction(null, null) : self::INSTRUCTIONS[$persona ?? 'chat'] ?? '';
    }
}
