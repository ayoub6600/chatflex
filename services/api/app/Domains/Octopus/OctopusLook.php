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
        'skin' => ['orange', 'pink', 'purple', 'blue', 'green', 'gold', 'red', 'mint'],
        'outfit' => ['none', 'bowtie', 'suit', 'jersey', 'farmla', 'scarf', 'hoodie'],
        'hat' => ['none', 'chechia', 'cap', 'crown', 'headphones', 'graduate', 'chef', 'flower'],
        'glasses' => ['none', 'round', 'sun', 'star', 'heart'],
        'style' => ['classic', 'kitten', 'bunny', 'robot', 'alien', 'ninja'],
    ];

    /** @return array{name: string, skin: string, outfit: string, hat: string, glasses: string, style: string, bubble: bool} */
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

    /** Fixed per customer, so it stays in the cached prompt prefix. Empty when the octopus has no name. */
    public function instruction(User $user): string
    {
        $name = $this->get($user)['name'];
        if ($name === '') {
            return '';
        }

        return "\nالزبون سمّاك «{$name}». هذا اسمك معاه: لو ناداك بيه رد عادي، ولو سألك شن اسمك قول «{$name}» "
            ."(وتقدر تقول إنك من شات فليكس). ما تعاودش الاسم في كل رد.\n";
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
