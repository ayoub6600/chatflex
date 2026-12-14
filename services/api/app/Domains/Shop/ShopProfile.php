<?php

namespace App\Domains\Shop;

use App\Models\User;
use Illuminate\Support\Facades\DB;
use RuntimeException;

/**
 * What a merchant teaches the assistant about their shop: info, products with prices, and
 * question/answer pairs. The assistant answers customers only from this, never inventing prices.
 */
final class ShopProfile
{
    public const FIELDS = ['name', 'about', 'hours', 'address', 'delivery', 'payment', 'notes', 'greeting'];

    public const MAX_ITEMS = 300;

    /** @return array<string, mixed> */
    public function show(User $user): array
    {
        $row = DB::table('shop_profiles')->where('user_id', $user->id)->first();
        $profile = ['auto_reply' => (bool) ($row->auto_reply ?? false), 'listed' => (bool) ($row->listed ?? false)];
        foreach (self::FIELDS as $field) {
            $profile[$field] = $row->{$field} ?? null;
        }

        return $profile + [
            'products' => $this->items($user, 'product'),
            'faqs' => $this->items($user, 'faq'),
            'ready' => $this->ready($user),
        ];
    }

    /** @param array<string, mixed> $data */
    public function save(User $user, array $data): array
    {
        $values = [];
        foreach (self::FIELDS as $field) {
            if (array_key_exists($field, $data)) {
                $values[$field] = filled($data[$field]) ? trim((string) $data[$field]) : null;
            }
        }
        if (array_key_exists('auto_reply', $data)) {
            $values['auto_reply'] = (bool) $data['auto_reply'];
            if ($values['auto_reply'] && ! $this->ready($user, $values)) {
                throw new RuntimeException('not_ready');
            }
        }
        if (array_key_exists('listed', $data)) {
            $values['listed'] = (bool) $data['listed'];
        }
        $exists = DB::table('shop_profiles')->where('user_id', $user->id)->exists();
        $values['updated_at'] = now();
        if ($exists) {
            DB::table('shop_profiles')->where('user_id', $user->id)->update($values);
        } else {
            DB::table('shop_profiles')->insert($values + ['user_id' => $user->id, 'created_at' => now()]);
        }

        return $this->show($user);
    }

    /** @param array{title: string, body?: ?string, price?: float|int|string|null, available?: bool} $data */
    public function addItem(User $user, string $kind, array $data): array
    {
        if (DB::table('shop_items')->where('user_id', $user->id)->count() >= self::MAX_ITEMS) {
            throw new RuntimeException('too_many');
        }
        DB::table('shop_items')->insert($this->itemValues($kind, $data) + ['user_id' => $user->id, 'kind' => $kind, 'created_at' => now()]);

        return $this->show($user);
    }

    /** @param array<string, mixed> $data */
    public function updateItem(User $user, int $id, array $data): array
    {
        $item = DB::table('shop_items')->where('user_id', $user->id)->where('id', $id)->first() ?? throw new RuntimeException('not_found');
        $merged = ['title' => $item->title, 'body' => $item->body, 'available' => (bool) $item->available,
            'price' => $item->price_dirhams === null ? null : $item->price_dirhams / 1000];
        DB::table('shop_items')->where('id', $id)->update($this->itemValues($item->kind, array_replace($merged, $data)));

        return $this->show($user);
    }

    public function deleteItem(User $user, int $id): array
    {
        DB::table('shop_items')->where('user_id', $user->id)->where('id', $id)->delete();

        return $this->show($user);
    }

    public function autoReplyOn(int $userId): bool
    {
        return (bool) DB::table('shop_profiles')->where('user_id', $userId)->value('auto_reply');
    }

    /**
     * The shop's facts as plain text for the assistant's instructions.
     * Unavailable products are listed as such, so the assistant can say «مش متوفر توا».
     */
    public function brief(int $userId, ?string $fallbackName = null): string
    {
        $row = DB::table('shop_profiles')->where('user_id', $userId)->first();
        $labels = ['name' => 'اسم المحل', 'about' => 'عن المحل', 'hours' => 'أوقات العمل', 'address' => 'العنوان',
            'delivery' => 'التوصيل', 'payment' => 'طرق الدفع', 'notes' => 'ملاحظات من صاحب المحل'];
        $lines = [];
        foreach ($labels as $field => $label) {
            $value = $field === 'name' ? ($row->name ?? null) ?: $fallbackName : ($row->{$field} ?? null);
            if (filled($value)) {
                $lines[] = "{$label}: ".mb_substr((string) $value, 0, 1500);
            }
        }
        $products = DB::table('shop_items')->where('user_id', $userId)->where('kind', 'product')->orderBy('id')->limit(200)->get();
        if ($products->isNotEmpty()) {
            $lines[] = 'المنتجات والأسعار:';
            foreach ($products as $p) {
                $price = $p->price_dirhams === null ? 'السعر: اسأل صاحب المحل' : 'السعر: '.self::lyd((int) $p->price_dirhams).' دينار';
                $lines[] = '- '.$p->title.' | '.$price.($p->available ? '' : ' | مش متوفر توا')
                    .($p->body ? ' | '.mb_substr($p->body, 0, 200) : '');
            }
        }
        $faqs = DB::table('shop_items')->where('user_id', $userId)->where('kind', 'faq')->orderBy('id')->limit(100)->get();
        if ($faqs->isNotEmpty()) {
            $lines[] = 'أسئلة وأجوبة من صاحب المحل:';
            foreach ($faqs as $f) {
                $lines[] = 'س: '.$f->title.' ج: '.mb_substr((string) $f->body, 0, 500);
            }
        }

        return mb_substr(implode("\n", $lines), 0, 12000);
    }

    public function greeting(int $userId): ?string
    {
        $greeting = DB::table('shop_profiles')->where('user_id', $userId)->value('greeting');

        return filled($greeting) ? (string) $greeting : null;
    }

    public static function lyd(int $dirhams): string
    {
        return rtrim(rtrim(number_format($dirhams / 1000, 3, '.', ''), '0'), '.');
    }

    /** Enough for the assistant to answer: a shop name plus at least something to answer from. */
    private function ready(User $user, array $pending = []): bool
    {
        $row = (array) (DB::table('shop_profiles')->where('user_id', $user->id)->first() ?? []);
        $row = array_replace($row, $pending);
        $hasInfo = filled($row['about'] ?? null) || filled($row['notes'] ?? null)
            || DB::table('shop_items')->where('user_id', $user->id)->exists();

        return filled($row['name'] ?? null) && $hasInfo;
    }

    /** @return list<array<string, mixed>> */
    private function items(User $user, string $kind): array
    {
        return DB::table('shop_items')->where('user_id', $user->id)->where('kind', $kind)->orderBy('id')->get()
            ->map(fn ($i) => ['id' => $i->id, 'title' => $i->title, 'body' => $i->body, 'available' => (bool) $i->available]
                + ($kind === 'product' ? ['price' => $i->price_dirhams === null ? null : (float) self::lyd((int) $i->price_dirhams)] : []))
            ->all();
    }

    private function itemValues(string $kind, array $data): array
    {
        $price = $data['price'] ?? null;

        return [
            'title' => mb_substr(trim((string) $data['title']), 0, 200),
            'body' => filled($data['body'] ?? null) ? mb_substr(trim((string) $data['body']), 0, 2000) : null,
            'price_dirhams' => $kind === 'product' && is_numeric($price) ? (int) round(((float) $price) * 1000) : null,
            'available' => (bool) ($data['available'] ?? true),
            'updated_at' => now(),
        ];
    }
}
