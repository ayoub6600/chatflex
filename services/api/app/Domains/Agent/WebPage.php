<?php

namespace App\Domains\Agent;

use DOMDocument;
use DOMElement;
use DOMXPath;
use GuzzleHttp\Cookie\CookieJar;
use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * The smart browser's eyes and hands, on the server and without a real browser (no Chromium:
 * the server is shared with other apps). It opens public https/http pages, reads their text,
 * numbers their links and forms, and sends a form. Only public internet addresses are reached
 * (each host is resolved and pinned, private and local addresses refused), pages are capped
 * in size and time, and password or card boxes are never filled.
 */
final class WebPage
{
    public const MAX_BYTES = 1_500_000;

    /** @var (\Closure(string): list<string>)|null tests replace DNS */
    public static ?\Closure $resolver = null;

    /**
     * @param  array<int, array<string, mixed>>  $cookies  the task's cookie jar, kept between steps
     * @return array{ok: bool, url: string, error?: string, title?: string, text?: string, links?: list<array{n: int, text: string, url: string}>, forms?: list<array<string, mixed>>, payment?: bool, login?: bool, cookies: array<int, array<string, mixed>>}
     */
    public static function open(string $url, array $cookies = [], string $method = 'GET', array $fields = []): array
    {
        $jar = new CookieJar(false, $cookies);
        $current = $url;
        for ($hop = 0; $hop < 5; $hop++) {
            $target = self::check($current);
            if ($target === null) {
                return ['ok' => false, 'url' => $current, 'error' => 'العنوان هذا ما نقدرش نفتحه.', 'cookies' => $jar->toArray()];
            }
            try {
                $request = Http::withHeaders([
                    'User-Agent' => 'Mozilla/5.0 (compatible; ChatFlexAgent/1.0; +https://chatflex.aljidartech.com)',
                    'Accept-Language' => 'ar,en;q=0.8',
                ])->connectTimeout(6)->timeout(15)->withOptions([
                    'allow_redirects' => false, 'cookies' => $jar,
                    'curl' => [CURLOPT_RESOLVE => [$target['host'].':'.$target['port'].':'.$target['ip']]],
                ]);
                $response = $method === 'POST'
                    ? $request->asForm()->post($current, $fields)
                    : $request->get($current, $method === 'GET' && $fields !== [] ? $fields : null);
            } catch (Throwable) {
                return ['ok' => false, 'url' => $current, 'error' => 'الموقع ما ردش.', 'cookies' => $jar->toArray()];
            }
            if ($response->redirect() && ($location = $response->header('Location')) !== '') {
                $current = self::absolute($current, $location) ?? '';
                $method = 'GET';
                $fields = [];

                continue;
            }
            if (! $response->successful()) {
                return ['ok' => false, 'url' => $current, 'error' => 'الموقع رجّع خطأ '.$response->status().'.', 'cookies' => $jar->toArray()];
            }
            $body = substr($response->body(), 0, self::MAX_BYTES);
            $type = strtolower($response->header('Content-Type'));
            if ($type !== '' && ! str_contains($type, 'html') && ! str_contains($type, 'text')) {
                return ['ok' => false, 'url' => $current, 'error' => 'هذا ملف مش صفحة.', 'cookies' => $jar->toArray()];
            }

            return ['ok' => true, 'url' => $current, 'cookies' => $jar->toArray()] + self::read($body, $current);
        }

        return ['ok' => false, 'url' => $current, 'error' => 'الموقع يحوّل بزاف.', 'cookies' => $jar->toArray()];
    }

    /** @return array{host: string, port: int, ip: string}|null a public address to pin the request to */
    public static function check(string $url): ?array
    {
        $parts = parse_url($url);
        $scheme = strtolower((string) ($parts['scheme'] ?? ''));
        $host = strtolower((string) ($parts['host'] ?? ''));
        if (! in_array($scheme, ['http', 'https'], true) || $host === '' || isset($parts['user']) || isset($parts['pass'])) {
            return null;
        }
        $port = (int) ($parts['port'] ?? ($scheme === 'https' ? 443 : 80));
        if (! in_array($port, [80, 443], true) || $host === 'localhost' || str_ends_with($host, '.local') || str_ends_with($host, '.internal')) {
            return null;
        }
        $ips = filter_var($host, FILTER_VALIDATE_IP) ? [$host] : (self::$resolver ? (self::$resolver)($host) : (gethostbynamel($host) ?: []));
        if ($ips === []) {
            return null;
        }
        foreach ($ips as $ip) {
            if (! filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE)) {
                return null;
            }
        }

        return ['host' => $host, 'port' => $port, 'ip' => $ips[0]];
    }

    public static function absolute(string $base, string $href): ?string
    {
        $href = trim($href);
        if ($href === '' || str_starts_with($href, '#') || preg_match('/^(javascript|mailto|tel|data):/i', $href)) {
            return null;
        }
        if (preg_match('#^https?://#i', $href)) {
            return $href;
        }
        $b = parse_url($base);
        if (! isset($b['scheme'], $b['host'])) {
            return null;
        }
        $root = $b['scheme'].'://'.$b['host'].(isset($b['port']) ? ':'.$b['port'] : '');
        if (str_starts_with($href, '//')) {
            return $b['scheme'].':'.$href;
        }
        if (str_starts_with($href, '/')) {
            return $root.$href;
        }
        if (str_starts_with($href, '?')) {
            return $root.($b['path'] ?? '/').$href;
        }
        $dir = preg_replace('#/[^/]*$#', '/', $b['path'] ?? '/');

        return $root.$dir.$href;
    }

    /** @return array{title: string, text: string, links: list<array{n: int, text: string, url: string}>, forms: list<array<string, mixed>>, payment: bool, login: bool} */
    public static function read(string $html, string $url): array
    {
        $doc = new DOMDocument;
        libxml_use_internal_errors(true);
        $doc->loadHTML('<?xml encoding="UTF-8">'.$html, LIBXML_NONET | LIBXML_NOERROR | LIBXML_NOWARNING);
        libxml_clear_errors();
        $xpath = new DOMXPath($doc);
        foreach (iterator_to_array($xpath->query('//script|//style|//noscript|//svg|//template')) as $node) {
            $node->parentNode?->removeChild($node);
        }
        $title = trim((string) ($xpath->query('//title')->item(0)?->textContent ?? ''));
        $links = [];
        $seen = [];
        foreach ($xpath->query('//a[@href]') as $a) {
            /** @var DOMElement $a */
            $text = self::squash($a->textContent ?: $a->getAttribute('title') ?: $a->getAttribute('aria-label'));
            $href = self::absolute($url, $a->getAttribute('href'));
            if ($href === null || $text === '' || isset($seen[$href]) || count($links) >= 80) {
                continue;
            }
            $seen[$href] = true;
            $links[] = ['n' => count($links) + 1, 'text' => mb_substr($text, 0, 80), 'url' => $href];
        }
        $forms = [];
        $payment = false;
        $login = false;
        foreach ($xpath->query('//form') as $form) {
            /** @var DOMElement $form */
            $fields = [];
            foreach ($xpath->query('.//input|.//select|.//textarea', $form) as $input) {
                /** @var DOMElement $input */
                $name = $input->getAttribute('name');
                $type = strtolower($input->tagName === 'input' ? ($input->getAttribute('type') ?: 'text') : $input->tagName);
                if ($name === '' || in_array($type, ['submit', 'button', 'image', 'reset', 'file'], true)) {
                    continue;
                }
                $hint = strtolower($name.' '.$input->getAttribute('autocomplete').' '.$input->getAttribute('id'));
                if (preg_match('/cc-|card|cvv|cvc|iban|expiry|exp-month/', $hint)) {
                    $payment = true;
                }
                if ($type === 'password') {
                    $login = true;
                }
                $field = ['name' => $name, 'type' => $type, 'value' => mb_substr($input->getAttribute('value'), 0, 200),
                    'label' => mb_substr(self::squash($input->getAttribute('placeholder') ?: $input->getAttribute('aria-label') ?: self::labelFor($xpath, $input)), 0, 60)];
                if ($type === 'select') {
                    $field['options'] = [];
                    foreach ($xpath->query('.//option', $input) as $option) {
                        /** @var DOMElement $option */
                        if (count($field['options']) < 30) {
                            $field['options'][] = ['value' => $option->getAttribute('value') !== '' ? $option->getAttribute('value') : self::squash($option->textContent), 'text' => mb_substr(self::squash($option->textContent), 0, 40)];
                        }
                        if ($option->hasAttribute('selected')) {
                            $field['value'] = $option->getAttribute('value') !== '' ? $option->getAttribute('value') : self::squash($option->textContent);
                        }
                    }
                }
                if (in_array($type, ['checkbox', 'radio'], true) && ! $input->hasAttribute('checked')) {
                    $field['value'] = '';
                    $field['option'] = $input->getAttribute('value') ?: 'on';
                }
                $fields[] = $field;
            }
            if ($fields === [] || count($forms) >= 8) {
                continue;
            }
            $method = strtoupper($form->getAttribute('method') ?: 'GET') === 'POST' ? 'POST' : 'GET';
            $forms[] = ['n' => count($forms) + 1, 'method' => $method, 'action' => self::absolute($url, $form->getAttribute('action') ?: $url) ?? $url,
                'fields' => array_slice($fields, 0, 40)];
        }
        if (preg_match('#/(checkout|payment|pay)(/|\?|$)#i', (string) parse_url($url, PHP_URL_PATH))) {
            $payment = true;
        }
        $body = $xpath->query('//body')->item(0);
        $text = mb_substr(self::squash($body?->textContent ?? $doc->textContent), 0, 7000);

        return ['title' => mb_substr($title, 0, 160), 'text' => $text, 'links' => $links, 'forms' => $forms, 'payment' => $payment, 'login' => $login];
    }

    private static function labelFor(DOMXPath $xpath, DOMElement $input): string
    {
        $id = $input->getAttribute('id');
        if ($id !== '' && ! str_contains($id, '"')) {
            $label = $xpath->query('//label[@for="'.$id.'"]')->item(0);
            if ($label) {
                return $label->textContent;
            }
        }

        return '';
    }

    private static function squash(string $text): string
    {
        return trim((string) preg_replace('/\s+/u', ' ', $text));
    }
}
