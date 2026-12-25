<?php

namespace App\Domains\Octopus;

use App\Models\User;

/**
 * «أخطبوطي»: each customer dresses their own cartoon octopus and names it. The app draws it;
 * the server keeps the choice with the account and tells the model its name.
 */
final class OctopusLook
{
    public const MAX_NAME = 20;

    /** Every option the app can draw; the first is the default. */
    public const OPTIONS = [
        'skin' => ['orange', 'pink', 'purple', 'blue', 'green', 'gold', 'red', 'mint', 'brown', 'gray'],
        'outfit' => ['none', 'bowtie', 'suit', 'jersey', 'farmla', 'scarf', 'hoodie'],
        'hat' => ['none', 'chechia', 'cap', 'crown', 'headphones', 'graduate', 'chef', 'flower', 'hijab'],
        'glasses' => ['none', 'round', 'sun', 'star', 'heart'],
        'style' => ['classic', 'kitten', 'bunny', 'robot', 'alien', 'ninja'],
        // Who it is: the octopus, an animal or a cartoon person (Dec 23).
        'character' => ['octopus', 'cat', 'bear', 'anime', 'woman', 'man', 'girl', 'boy', 'haj', 'hajja', 'tuareg', 'bride'],
        'tone' => ['tan', 'light', 'brown', 'dark'],
    ];

    /** @return array{name: string, skin: string, outfit: string, hat: string, glasses: string, style: string, character: string, tone: string, bubble: bool} */
    public function get(User $user): array
    {
        $saved = is_array($user->octopus) ? $user->octopus : [];

        return $this->normalize($saved);
    }

    /** @param array<string, mixed> $data already validated */
    public function save(User $user, array $data): array
    {
        $look = $this->normalize(array_merge($this->get($user), $data));
        $user->forceFill(['octopus' => $look])->save();

        return $look;
    }

    /** @return array<string, list<string>|string> validation rules for PUT /octopus */
    public static function rules(): array
    {
        $rules = ['name' => ['sometimes', 'nullable', 'string', 'max:'.self::MAX_NAME], 'bubble' => ['sometimes', 'boolean']];
        foreach (self::OPTIONS as $key => $values) {
            $rules[$key] = ['sometimes', 'string', 'in:'.implode(',', $values)];
        }

        return $rules;
    }

    /** What the octopus looks like in the app when the customer picked another character. */
    private const CHARACTER_NAMES = [
        'cat' => 'قطوس كرتوني', 'bear' => 'دبدوب كرتوني', 'anime' => 'شخصية أنمي', 'woman' => 'بنية كرتونية',
        'man' => 'راجل كرتوني', 'girl' => 'طفلة كرتونية', 'boy' => 'ولد كرتوني',
        'haj' => 'حاج ليبي كرتوني بالشنة الحمرا والجرد', 'hajja' => 'حاجة ليبية كرتونية بالردا الأبيض والذهب',
        'tuareg' => 'طارقي كرتوني بالتاقلموست الزرقا', 'bride' => 'عروسة ليبية كرتونية بالأحمر والذهب',
    ];

    /** Fixed per customer, so it stays in the cached prompt prefix. Empty for the unnamed octopus. */
    public function instruction(User $user): string
    {
        $look = $this->get($user);
        $out = '';
        if ($look['name'] !== '') {
            $out .= "\nاسمك «{$look['name']}»، الزبون هو اللي سمّاك. هذا اسمك الوحيد معاه: لو ناداك بيه رد عادي، ولو سألك شن اسمك ولا عرّفت بروحك قول «{$look['name']}» "
                .'(وتقدر تقول إنك من شات فلكس). ما تقولش على روحك «الأخطبوط» ولا «ChatFlex» ولا «ليبو»، ولو لقيت اسم ثاني ليك في كلام قديم انساه: الزبون بدّله. '
                ."ما تعاودش الاسم في كل رد.\n";
        }
        $shape = self::CHARACTER_NAMES[$look['character']] ?? null;
        if ($shape !== null) {
            $out .= "\nالزبون اختارلك في التطبيق شكل {$shape} بدل الأخطبوط: لو سألك عن شكلك أو جاب سيرته، احكي على هالشكل مش على الأخطبوط.\n";
        }

        return $out;
    }

    /** What the app calls the character in its own words: the customer's name for it, or the octopus. */
    public function callName(?User $user): ?string
    {
        $name = $user === null ? '' : $this->get($user)['name'];

        return $name === '' ? null : $name;
    }

    /** @param array<string, mixed> $look */
    private function normalize(array $look): array
    {
        $name = trim(preg_replace('/[\p{C}\[\]{}<>«»"]+/u', '', (string) ($look['name'] ?? '')) ?? '');
        $out = ['name' => mb_substr($name, 0, self::MAX_NAME)];
        foreach (self::OPTIONS as $key => $values) {
            $value = (string) ($look[$key] ?? '');
            $out[$key] = in_array($value, $values, true) ? $value : $values[0];
        }
        $out['bubble'] = (bool) ($look['bubble'] ?? true);

        return $out;
    }
}
