<?php

namespace App\Domains\Libo;

/**
 * Removes personal data from text before it can enter Libo's training set.
 *
 * It replaces emails, links, phone numbers, card/account numbers, long digit runs and any
 * known person names (passed in, e.g. every account name) with fixed placeholders, so the
 * model learns the dialect and never a real customer's details. Addresses are masked when
 * they follow a cue word such as «عنواني» or «ساكن في».
 */
final class PiiScrubber
{
    public const NAME = '[اسم]';

    public const PHONE = '[رقم_هاتف]';

    public const EMAIL = '[ايميل]';

    public const LINK = '[رابط]';

    public const NUMBER = '[رقم]';

    public const ADDRESS = '[عنوان]';

    /** @var list<string> */
    private array $names;

    /** @param  iterable<string>  $knownNames  real names to mask (account names etc.) */
    public function __construct(iterable $knownNames = [])
    {
        $names = [];
        foreach ($knownNames as $name) {
            foreach (preg_split('/\s+/u', trim((string) $name)) ?: [] as $part) {
                // Single short tokens ("Al", "بن") would erase ordinary words; keep real name parts only.
                if (mb_strlen($part) >= 3 && ! preg_match('/^\d+$/u', $part)) {
                    $names[mb_strtolower($part)] = $part;
                }
            }
        }
        // Longest first so "Mohammed" is masked before "Moh".
        $names = array_values($names);
        usort($names, fn ($a, $b) => mb_strlen($b) <=> mb_strlen($a));
        $this->names = $names;
    }

    public function scrub(string $text): string
    {
        $text = $this->toAsciiDigits($text);
        $text = preg_replace('/[\w.+-]+@[\w-]+(\.[\w-]+)+/u', self::EMAIL, $text) ?? $text;
        $text = preg_replace('~\b(?:https?://|www\.)\S+~iu', self::LINK, $text) ?? $text;
        // Libyan and international phone numbers: +218 91 234 5678, 00218..., 091-2345678, 0912345678.
        $text = preg_replace('/(?<!\d)(?:\+|00)?\d{1,3}?[\s.-]?\(?\d{2,3}\)?[\s.-]?\d{3}[\s.-]?\d{3,4}(?!\d)/u', self::PHONE, $text) ?? $text;
        $text = preg_replace('/(?<!\d)0?9[1-5][\s.-]?\d{3}[\s.-]?\d{4}(?!\d)/u', self::PHONE, $text) ?? $text;
        // Any other run of 6+ digits (cards, IBANs, national ids, plate numbers).
        $text = preg_replace('/(?<!\d)\d(?:[\s-]?\d){5,}(?!\d)/u', self::NUMBER, $text) ?? $text;
        $text = preg_replace('/((?:عنواني|عنوانه|عنوانها|العنوان|ساكن في|ساكنة في|نسكن في|بيتنا في|بيتي في|حي|شارع)\s*[:：]?\s*)([^\n،,.!؟?]{2,60})/u', '$1'.self::ADDRESS, $text) ?? $text;
        foreach ($this->names as $name) {
            $quoted = preg_quote($name, '/');
            $text = preg_replace('/(?<![\p{L}\p{M}])'.$quoted.'(?![\p{L}\p{M}])/iu', self::NAME, $text) ?? $text;
        }

        return trim($text);
    }

    /** True when the text is mostly placeholders and carries no dialect worth learning. */
    public function isUseless(string $scrubbed): bool
    {
        $left = trim(str_replace([self::NAME, self::PHONE, self::EMAIL, self::LINK, self::NUMBER, self::ADDRESS], '', $scrubbed));

        return mb_strlen(preg_replace('/[\s\p{P}]+/u', '', $left) ?? '') < 2;
    }

    private function toAsciiDigits(string $text): string
    {
        return strtr($text, [
            '٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9',
            '۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9',
        ]);
    }
}
