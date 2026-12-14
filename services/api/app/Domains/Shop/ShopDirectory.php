<?php

namespace App\Domains\Shop;

use Illuminate\Support\Facades\DB;

/**
 * «وريني آيفون 17»: products with prices from Libyan shops on ChatFlex that chose to be
 * listed (shop_profiles.listed), shown under the picture with the shop's name and address.
 */
final class ShopDirectory
{
    /** Words that say what the person wants, not what they want to see. */
    private const SKIP = ['وريني', 'ورّيني', 'صورة', 'صور', 'نبي', 'نبغي', 'نشوف', 'شنو', 'كيف', 'سعر', 'بكم', 'قداش', 'show', 'picture', 'photo', 'image', 'the', 'and', 'for', 'with'];

    /**
     * @param  list<string>  $queries  the English search words the assistant wrote
     * @return list<array{title: string, price: ?string, shop: string, address: ?string}>
     */
    public function offers(string $message, array $queries): array
    {
        $words = [];
        foreach ([$message, ...$queries] as $text) {
            foreach (preg_split('/[^\p{L}\p{N}]+/u', mb_strtolower($text)) ?: [] as $word) {
                if (mb_strlen($word) >= 3 && ! in_array($word, self::SKIP, true)) {
                    $words[$word] = true;
                }
            }
        }
        $words = array_slice(array_keys($words), 0, 8);
        if ($words === []) {
            return [];
        }
        $rows = DB::table('shop_items')->join('shop_profiles', 'shop_profiles.user_id', '=', 'shop_items.user_id')
            ->where('shop_profiles.listed', true)->whereNotNull('shop_profiles.name')
            ->where('shop_items.kind', 'product')->where('shop_items.available', true)
            ->where(function ($query) use ($words) {
                foreach ($words as $word) {
                    $query->orWhere('shop_items.title', 'like', '%'.addcslashes($word, '%_\\').'%');
                }
            })
            ->limit(40)->get(['shop_items.title', 'shop_items.price_dirhams', 'shop_profiles.name', 'shop_profiles.address']);

        return $rows->map(function ($row) use ($words) {
            $title = mb_strtolower($row->title);

            return ['score' => count(array_filter($words, fn ($word) => str_contains($title, $word))), 'row' => $row];
        })->sortByDesc('score')->take(3)->map(fn ($hit) => [
            'title' => $hit['row']->title,
            'price' => $hit['row']->price_dirhams === null ? null : ShopProfile::lyd((int) $hit['row']->price_dirhams),
            'shop' => $hit['row']->name,
            'address' => $hit['row']->address,
        ])->values()->all();
    }

    /** @param  list<array{title: string, price: ?string, shop: string, address: ?string}>  $offers */
    public static function text(array $offers): string
    {
        if ($offers === []) {
            return '';
        }
        $lines = array_map(fn ($offer) => '• '.$offer['title'].($offer['price'] === null ? '' : ' — '.$offer['price'].' د.ل')
            .' · '.$offer['shop'].($offer['address'] ? ' ('.mb_substr($offer['address'], 0, 60).')' : ''), $offers);

        return "\n\n🛍️ في محلات ليبيا:\n".implode("\n", $lines);
    }
}
