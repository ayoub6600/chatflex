<?php

namespace App\Domains\Ai;

/** ChatFlex speaks Libyan Arabic; a customer who writes in English is answered in English. */
final class ReplyLanguage
{
    /** Sent just before the message, so it wins over the dialect rules in the fixed instructions. */
    public const ENGLISH_INSTRUCTION = "\nThe customer wrote this message in English. Write your whole answer in clear, natural English "
        ."(refusals included), not in Arabic. Keep the [[…]] lines exactly as described.\n";

    /** Everyday English words that Libyan written in Latin letters («shen ndir tawa») does not use. */
    private const COMMON = '/\b(the|a|an|of|is|are|my|me|you|your|her|his|him|with|and|for|to|this|that|what|how|why|write|draw|make|change|remove|please|hello)\b/i';

    public static function isEnglish(string $text): bool
    {
        return preg_match('/\p{Arabic}/u', $text) !== 1 && preg_match(self::COMMON, $text) === 1;
    }
}
