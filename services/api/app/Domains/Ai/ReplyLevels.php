<?php

namespace App\Domains\Ai;

/**
 * The model picker in the app: "auto", "fast" (short and quick) or "smart" (deeper thinking).
 * Smart uses the stronger paid model, so it is for subscribers and the owner only; free
 * customers asking for it get auto.
 */
final class ReplyLevels
{
    public const NAMES = ['auto', 'fast', 'smart'];

    private const INSTRUCTIONS = [
        'fast' => "\nالشخص اختار «سريع»: جاوب على طول باختصار، سطرين أو ثلاثة بالكثير، بدون مقدمات.\n",
        'smart' => "\nالشخص اختار «ذكي»: فكّر مزبوط قبل ما تجاوب، رتّب الجواب بنقاط أو خطوات لما يحتاج، "
            ."وتأكد من الحسابات والمعلومات. خليه واضح ومفيد، مش طويل على الفاضي.\n",
    ];

    /** The level actually used: smart only with a plan or for the owner. */
    public static function resolve(?string $level, bool $mayThink): string
    {
        $level = in_array($level, self::NAMES, true) ? $level : 'auto';

        return $level === 'smart' && ! $mayThink ? 'auto' : $level;
    }

    public static function instruction(string $level): string
    {
        return self::INSTRUCTIONS[$level] ?? '';
    }
}
