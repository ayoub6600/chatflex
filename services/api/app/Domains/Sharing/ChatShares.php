<?php

namespace App\Domains\Sharing;

use App\Models\Conversation;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * «شارك الدردشة»: a link to a read-only copy of a chat, up to the moment it was shared.
 * A friend opens it on the web, then continues it in their own account (a copy of their own:
 * the sharer's chat never changes). The sharer can stop the link at any time.
 */
final class ChatShares
{
    /** The most messages a link shows and a friend's copy takes. */
    public const MAX_MESSAGES = 200;

    /** Notes for the server inside a reply (`[[DRAW:…]]`, `[[DREW:…]]`…), never shown to anyone. */
    private const NOTES = '/\n*\[\[[A-Z0-9_]+(?::[^\]\n]*)?\]\]/u';

    /**
     * Shares the chat as it is now. Sharing again moves the same link forward to the newest message.
     *
     * @return array{token: string, url: string}
     */
    public function share(Conversation $conversation): array
    {
        $last = (int) $conversation->messages()->max('id');
        abort_if($last === 0, 422, 'Nothing to share yet.');
        $existing = DB::table('conversation_shares')->where('conversation_id', $conversation->id)->whereNull('revoked_at')->first();
        if ($existing !== null) {
            DB::table('conversation_shares')->where('id', $existing->id)->update(['last_message_id' => $last, 'updated_at' => now()]);
            $token = $existing->token;
        } else {
            $token = Str::random(22);
            DB::table('conversation_shares')->insert([
                'token' => $token, 'conversation_id' => $conversation->id, 'user_id' => $conversation->user_id,
                'last_message_id' => $last, 'created_at' => now(), 'updated_at' => now(),
            ]);
        }

        return ['token' => $token, 'url' => self::url($token)];
    }

    /** Stops every link of this chat: opening it says the link was stopped. */
    public function stop(Conversation $conversation): void
    {
        DB::table('conversation_shares')->where('conversation_id', $conversation->id)->whereNull('revoked_at')
            ->update(['revoked_at' => now(), 'updated_at' => now()]);
    }

    public static function url(string $token): string
    {
        return rtrim((string) config('app.url'), '/').'/s/'.$token;
    }

    /**
     * What a link shows, or null when it doesn't exist, was stopped or its chat was deleted.
     *
     * @return array{share: object, title: string, messages: list<array{role: string, content: string, has_image: bool}>}|null
     */
    public function open(string $token, bool $count = false): ?array
    {
        if (preg_match('/^[A-Za-z0-9]{16,32}$/', $token) !== 1) {
            return null;
        }
        $share = DB::table('conversation_shares')->where('token', $token)->whereNull('revoked_at')->first();
        $conversation = $share === null ? null : Conversation::whereKey($share->conversation_id)->whereNull('hidden_at')->first();
        if ($conversation === null) {
            return null;
        }
        if ($count) {
            DB::table('conversation_shares')->where('id', $share->id)->increment('opens');
        }
        $messages = $conversation->messages()->where('id', '<=', $share->last_message_id)
            ->orderByDesc('id')->limit(self::MAX_MESSAGES)->get(['role', 'content', 'image_path'])->reverse()->values()
            ->map(fn ($message) => ['role' => (string) $message->role, 'content' => self::clean((string) $message->content),
                'has_image' => $message->image_path !== null])
            ->filter(fn ($message) => $message['content'] !== '' || $message['has_image'])->values()->all();

        return ['share' => $share, 'title' => (string) $conversation->title, 'messages' => $messages];
    }

    /**
     * The friend's own copy of the shared chat, made once per link: opening it again returns the same chat.
     *
     * @return array{id: int, title: string}|null
     */
    public function continueAs(int $userId, string $token): ?array
    {
        $shared = $this->open($token);
        if ($shared === null) {
            return null;
        }
        $share = $shared['share'];
        $mine = Conversation::where('user_id', $userId)->where('shared_from', $share->id)->whereNull('hidden_at')->first();
        if ($mine !== null) {
            return ['id' => (int) $mine->id, 'title' => (string) $mine->title];
        }

        return DB::transaction(function () use ($userId, $shared, $share) {
            $conversation = new Conversation(['title' => mb_substr($shared['title'], 0, 120)]);
            $conversation->user_id = $userId;
            $conversation->client_request_key = (string) Str::uuid();
            $conversation->shared_from = $share->id;
            $conversation->save();
            $now = now();
            $rows = array_map(fn (array $message) => [
                'conversation_id' => $conversation->id, 'role' => $message['role'],
                // Photos stay with the person who sent them: the copy says a photo was there.
                'content' => $message['has_image'] ? trim($message['content']."\n📷") : $message['content'],
                'created_at' => $now, 'updated_at' => $now,
            ], $shared['messages']);
            foreach (array_chunk($rows, 100) as $chunk) {
                DB::table('messages')->insert($chunk);
            }
            DB::table('conversation_shares')->where('id', $share->id)->increment('continues');

            return ['id' => (int) $conversation->id, 'title' => (string) $conversation->title];
        });
    }

    /** A message as anyone may read it: no notes meant for the server. */
    public static function clean(string $content): string
    {
        return trim((string) preg_replace(self::NOTES, '', $content));
    }

    /**
     * A reply as safe HTML for the shared page: tables, charts (as bars), pictures, links, bold, headings.
     * Everything is escaped first; only these few shapes become markup.
     */
    public static function html(string $content): string
    {
        $out = [];
        $lines = preg_split('/\r?\n/', $content) ?: [];
        $count = count($lines);
        for ($i = 0; $i < $count; $i++) {
            $line = $lines[$i];
            if (preg_match('/^\s*```\s*chart\s*$/i', $line) === 1) {
                $json = '';
                for ($i++; $i < $count && trim($lines[$i]) !== '```'; $i++) {
                    $json .= $lines[$i]."\n";
                }
                $out[] = self::chartHtml($json);

                continue;
            }
            if (str_starts_with(trim($line), '|')) {
                $rows = [];
                for (; $i < $count && str_starts_with(trim($lines[$i]), '|'); $i++) {
                    $rows[] = trim($lines[$i]);
                }
                $i--;
                $out[] = self::tableHtml($rows);

                continue;
            }
            if (preg_match('/^\s*!\[([^\]\n]{0,300})\]\((https:\/\/[^\s)]+)\)\s*$/u', $line, $picture) === 1) {
                $out[] = '<img class="pic" loading="lazy" alt="'.e($picture[1]).'" src="'.e($picture[2]).'">';

                continue;
            }
            if (preg_match('/^\s*#{1,4}\s+(.+)$/u', $line, $heading) === 1) {
                $out[] = '<h3>'.self::inline($heading[1]).'</h3>';

                continue;
            }
            $out[] = trim($line) === '' ? '<br>' : '<p>'.self::inline(preg_replace('/^\s*[-*]\s+/u', '• ', $line) ?? $line).'</p>';
        }

        return implode("\n", $out);
    }

    private static function inline(string $text): string
    {
        $html = e($text);
        $html = (string) preg_replace('/\*\*(.+?)\*\*/u', '<b>$1</b>', $html);

        return (string) preg_replace_callback('/\[([^\]\n]{1,120})\]\((https:\/\/[^\s)]+)\)/u',
            fn ($m) => '<a href="'.$m[2].'" rel="nofollow noopener" target="_blank">'.$m[1].'</a>', $html);
    }

    /** @param list<string> $rows */
    private static function tableHtml(array $rows): string
    {
        $cells = fn (string $row) => array_map('trim', explode('|', trim($row, " \t|")));
        $rows = array_values(array_filter($rows, fn ($row) => preg_match('/^\|?[\s:\-|]+\|?$/', $row) !== 1));
        if ($rows === []) {
            return '';
        }
        $html = '<div class="tbl"><table><thead><tr>';
        foreach ($cells(array_shift($rows)) as $cell) {
            $html .= '<th>'.self::inline($cell).'</th>';
        }
        $html .= '</tr></thead><tbody>';
        foreach ($rows as $row) {
            $html .= '<tr>';
            foreach ($cells($row) as $cell) {
                $html .= '<td>'.self::inline($cell).'</td>';
            }
            $html .= '</tr>';
        }

        return $html.'</tbody></table></div>';
    }

    private static function chartHtml(string $json): string
    {
        $chart = json_decode($json, true);
        $labels = is_array($chart['labels'] ?? null) ? array_values($chart['labels']) : [];
        $series = is_array($chart['series'] ?? null) ? array_values($chart['series']) : [];
        if ($labels === [] || $series === []) {
            return '';
        }
        $values = array_map(fn ($s) => array_map('floatval', array_values(is_array($s['values'] ?? null) ? $s['values'] : [])), $series);
        $max = max(1e-9, ...array_map('abs', array_merge(...$values)));
        $unit = is_string($chart['unit'] ?? null) ? ' '.$chart['unit'] : '';
        $html = '<figure class="chart">'.(is_string($chart['title'] ?? null) ? '<figcaption>📊 '.e($chart['title']).'</figcaption>' : '');
        foreach ($labels as $index => $label) {
            $html .= '<div class="row"><span class="lbl">'.e((string) $label).'</span><span class="bars">';
            foreach ($values as $s => $list) {
                $value = $list[$index] ?? 0.0;
                $html .= '<span class="bar s'.($s % 3).'" style="width:'.round(abs($value) / $max * 100, 1).'%"></span>'
                    .'<span class="val">'.e(rtrim(rtrim(number_format($value, 2, '.', ''), '0'), '.').$unit).'</span>';
            }
            $html .= '</span></div>';
        }

        return $html.'</figure>';
    }
}
