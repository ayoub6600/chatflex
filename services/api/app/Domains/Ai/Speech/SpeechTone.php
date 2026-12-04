<?php

namespace App\Domains\Ai\Speech;

/**
 * Picks the feeling a spoken reply should carry. A light keyword guess keeps
 * it free and fast; when it is unsure it stays warm rather than guessing.
 */
final class SpeechTone
{
    private const HAPPY = ['مبروك', 'مبارك', 'هههه', 'فرحان', 'فرحت', 'ممتاز', 'رائع', 'زين واجد', 'يا سلام', 'تبارك', 'نجحت', 'congrat', 'great news', 'awesome', '🎉', '😄', '😂'];

    private const SAD = ['الله يرحم', 'رحمه الله', 'البقاء لله', 'آسف', 'اسف', 'معليش', 'حزين', 'حزن', 'سامحني', 'الله يصبر', 'ربي يشفي', 'شفاك', 'مريض', 'توفى', 'توفي', 'sorry', 'condolence', '😢'];

    private const CALM = ['تنفس', 'اهدأ', 'هدي روحك', 'ما تقلقش', 'متخافش', 'ما تخافش', 'خطوة بخطوة', 'calm', 'relax'];

    /** @return 'warm'|'happy'|'sad'|'calm' */
    public static function guess(string $text): string
    {
        $lower = mb_strtolower($text);
        foreach (['sad' => self::SAD, 'happy' => self::HAPPY, 'calm' => self::CALM] as $tone => $words) {
            foreach ($words as $word) {
                if (str_contains($lower, $word)) {
                    return $tone;
                }
            }
        }

        return 'warm';
    }
}
