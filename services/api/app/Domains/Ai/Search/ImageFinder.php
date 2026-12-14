<?php

namespace App\Domains\Ai\Search;

use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * «ورّيني»: when the person asks to see something, the assistant ends its reply with a
 * [[SHOW]] line of English search words; this finds a free picture for it on Wikimedia
 * Commons (no key, free licences) and the app shows it with the octopus pointing at it.
 * With a Brave Search key, real web photos (products, shops, brands) come first; Openverse
 * (free, no key) is tried when Commons has nothing.
 */
final class ImageFinder
{
    public const MARKER = '[[SHOW]]';

    private const ENDPOINT = 'https://commons.wikimedia.org/w/api.php';

    public static function instruction(): string
    {
        return "\nلو الشخص طلب يشوف صورة لحاجة (منتج، ماركة، موبايل، سيارة، مكان، حيوان، أكلة، معلم، شخصية مشهورة، أي حاجة)، ما تقولش ما نقدرش: جاوبه عادي واكتب في آخر ردك سطر وحده يبدأ بـ "
            .self::MARKER." وبعده كلمات بحث قصيرة بالإنجليزي للصورة. لو طلب رابط أو تطبيق تعرفه من المعلومات، حط الرابط كامل يبدأ بـ https.\n";
    }

    /**
     * Pulls the [[SHOW]] line out of a reply.
     *
     * @return array{text: string, query: ?string}
     */
    public static function extract(string $reply): array
    {
        $query = null;
        $kept = [];
        foreach (preg_split('/\R/u', $reply) ?: [] as $line) {
            $trimmed = ltrim($line);
            if (str_starts_with($trimmed, self::MARKER)) {
                $words = trim(mb_substr($trimmed, mb_strlen(self::MARKER)), " :：-\t");
                $query ??= $words === '' ? null : mb_substr($words, 0, 100);

                continue;
            }
            $kept[] = $line;
        }

        return ['text' => trim(implode("\n", $kept)), 'query' => $query];
    }

    /** @return array{title: string, url: string}|null */
    public function find(string $query): ?array
    {
        return $this->fromBrave($query) ?? $this->fromCommons($query) ?? $this->fromOpenverse($query);
    }

    /** @return array{title: string, url: string}|null */
    private function fromBrave(string $query): ?array
    {
        $key = trim((string) config('chatflex.image_search.brave_key', ''));
        if ($key === '') {
            return null;
        }
        try {
            $response = Http::withHeaders(['X-Subscription-Token' => $key])->acceptJson()->connectTimeout(4)->timeout(8)
                ->get('https://api.search.brave.com/res/v1/images/search', ['q' => $query, 'count' => 5, 'safesearch' => 'strict']);
        } catch (Throwable) {
            return null;
        }
        foreach ((array) $response->json('results', []) as $result) {
            $url = $result['properties']['url'] ?? $result['thumbnail']['src'] ?? null;
            if (is_string($url) && str_starts_with($url, 'https://')) {
                return ['title' => self::title((string) ($result['title'] ?? $query)), 'url' => $url];
            }
        }

        return null;
    }

    /** @return array{title: string, url: string}|null */
    private function fromOpenverse(string $query): ?array
    {
        try {
            $response = Http::withHeaders(['User-Agent' => 'ChatFlex/1.0 (https://chatflex.aljidartech.com)'])
                ->acceptJson()->connectTimeout(4)->timeout(8)
                ->get('https://api.openverse.org/v1/images/', ['q' => $query, 'page_size' => 5, 'mature' => 'false']);
        } catch (Throwable) {
            return null;
        }
        foreach ((array) $response->json('results', []) as $result) {
            $url = $result['url'] ?? null;
            if (is_string($url) && str_starts_with($url, 'https://') && preg_match('/\.(jpe?g|png|webp)(\?|$)/i', $url) === 1) {
                return ['title' => self::title((string) ($result['title'] ?? $query)), 'url' => $url];
            }
        }

        return null;
    }

    private static function title(string $title): string
    {
        return mb_substr(trim(str_replace(['[', ']', '(', ')', "\n"], ' ', $title)), 0, 80);
    }

    /** @return array{title: string, url: string}|null */
    private function fromCommons(string $query): ?array
    {
        try {
            $response = Http::withHeaders(['User-Agent' => 'ChatFlex/1.0 (https://chatflex.aljidartech.com)'])
                ->acceptJson()->connectTimeout(4)->timeout(8)
                ->get(self::ENDPOINT, [
                    'action' => 'query', 'format' => 'json', 'formatversion' => 2,
                    'generator' => 'search', 'gsrsearch' => $query.' filetype:bitmap', 'gsrnamespace' => 6, 'gsrlimit' => 5,
                    'prop' => 'imageinfo', 'iiprop' => 'url|mime', 'iiurlwidth' => 900,
                ]);
        } catch (Throwable) {
            return null;
        }
        $pages = (array) $response->json('query.pages', []);
        usort($pages, fn ($a, $b) => ($a['index'] ?? 99) <=> ($b['index'] ?? 99));
        foreach ($pages as $page) {
            $info = $page['imageinfo'][0] ?? null;
            $url = $info['thumburl'] ?? $info['url'] ?? null;
            if (is_string($url) && str_starts_with($url, 'https://upload.wikimedia.org/')
                && in_array($info['mime'] ?? '', ['image/jpeg', 'image/png', 'image/webp'], true)) {
                $title = preg_replace('/^File:|\.\w+$/u', '', (string) ($page['title'] ?? $query)) ?? $query;

                return ['title' => mb_substr(str_replace(['[', ']', '(', ')'], '', $title), 0, 80), 'url' => $url];
            }
        }

        return null;
    }

    /** The picture under the reply, as ![title](url) the app shows as a card. */
    public static function markdown(array $image): string
    {
        return "\n\n![".$image['title'].']('.$image['url'].')';
    }
}
