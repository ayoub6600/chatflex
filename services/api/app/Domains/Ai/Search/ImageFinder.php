<?php

namespace App\Domains\Ai\Search;

use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * «ورّيني»: when the person asks to see something, the assistant ends its reply with a
 * [[SHOW]] line of English search words; this finds a real picture for it on the web and the
 * app shows it with the octopus pointing at it.
 *
 * Sources, best first: Brave image search (the whole web, products and brands included;
 * needs CHATFLEX_BRAVE_SEARCH_KEY, about 1,000 free searches a month), then Openverse and
 * Wikimedia Commons (no key, free licences) when there is no key or nothing was found.
 */
final class ImageFinder
{
    public const MARKER = '[[SHOW]]';

    private const ENDPOINT = 'https://commons.wikimedia.org/w/api.php';

    private const BRAVE = 'https://api.search.brave.com/res/v1/images/search';

    private const OPENVERSE = 'https://api.openverse.org/v1/images/';

    public static function instruction(): string
    {
        return "\nلو الشخص طلب يشوف صورة حقيقية لحاجة (منتج بالماركة والموديل، مكان، حيوان، أكلة، شخص مشهور، أي شي)، جاوبه عادي واكتب في آخر ردك سطر وحده يبدأ بـ "
            .self::MARKER." وبعده كلمات بحث قصيرة ودقيقة بالإنجليزي للصورة (مثلا: iPhone 17 Pro Max orange). ما تقولش إنك ما تقدرش تجيب صور.\n"
            .'لو طلب يقارن بين حاجتين (مثلا «قارنلي بين سامسونج S26 وآيفون 17»)، اكتب سطرين '
            .self::MARKER." واحد لكل حاجة، وقبلهم الفروقات المهمة كنقاط قصيرة بالشكل هذا: «• الشاشة: … مقابل …».\n"
            ."لو طلب رابط أو تطبيق تعرفه من المعلومات، حط الرابط كامل يبدأ بـ https.\n";
    }

    /**
     * Pulls the [[SHOW]] lines (at most two, to compare) out of a reply.
     *
     * @return array{text: string, queries: list<string>}
     */
    public static function extract(string $reply): array
    {
        $queries = [];
        $kept = [];
        foreach (preg_split('/\R/u', $reply) ?: [] as $line) {
            $trimmed = ltrim($line);
            if (str_starts_with($trimmed, self::MARKER)) {
                $words = trim(mb_substr($trimmed, mb_strlen(self::MARKER)), " :：-\t");
                if ($words !== '' && count($queries) < 2) {
                    $queries[] = mb_substr($words, 0, 100);
                }

                continue;
            }
            $kept[] = $line;
        }

        return ['text' => trim(implode("\n", $kept)), 'queries' => $queries];
    }

    /** @return array{title: string, url: string}|null */
    public function find(string $query): ?array
    {
        return $this->brave($query) ?? $this->openverse($query) ?? $this->commons($query);
    }

    /** @return array{title: string, url: string}|null */
    private function brave(string $query): ?array
    {
        $key = trim((string) config('chatflex.search.brave_key', ''));
        if ($key === '') {
            return null;
        }
        try {
            $response = Http::withHeaders(['X-Subscription-Token' => $key])->acceptJson()->connectTimeout(4)->timeout(8)
                ->get(self::BRAVE, ['q' => $query, 'count' => 5, 'safesearch' => 'strict']);
        } catch (Throwable) {
            return null;
        }
        foreach ((array) $response->json('results', []) as $result) {
            // Brave's own copy of the picture loads on the phone even when the shop's site blocks outside links.
            $url = $result['thumbnail']['src'] ?? $result['properties']['url'] ?? null;
            if (is_string($url) && str_starts_with($url, 'https://')) {
                return ['title' => self::title((string) ($result['title'] ?? $query)), 'url' => $url];
            }
        }

        return null;
    }

    /** @return array{title: string, url: string}|null */
    private function openverse(string $query): ?array
    {
        try {
            $response = Http::withHeaders(['User-Agent' => 'ChatFlex/1.0 (https://chatflex.aljidartech.com)'])
                ->acceptJson()->connectTimeout(4)->timeout(8)
                ->get(self::OPENVERSE, ['q' => $query, 'page_size' => 5, 'mature' => 'false']);
        } catch (Throwable) {
            return null;
        }
        foreach ((array) $response->json('results', []) as $result) {
            $url = $result['thumbnail'] ?? $result['url'] ?? null;
            if (is_string($url) && str_starts_with($url, 'https://')) {
                return ['title' => self::title((string) ($result['title'] ?? $query)), 'url' => $url];
            }
        }

        return null;
    }

    private static function title(string $title): string
    {
        return mb_substr(trim(str_replace(['[', ']', '(', ')', "\n"], ' ', strip_tags($title))), 0, 80);
    }

    /** @return array{title: string, url: string}|null */
    private function commons(string $query): ?array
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
