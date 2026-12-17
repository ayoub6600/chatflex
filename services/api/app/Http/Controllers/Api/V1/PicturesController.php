<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * «ألبومي»: every picture the octopus showed or drew for this person, and the weekly
 * snake game board (the game played while a picture is drawn).
 */
class PicturesController extends Controller
{
    private const PICTURE = '/!\[([^\]\n]{0,300})\]\((https:\/\/[^\s)]+)\)/u';

    /** The most a score can be on a 14×14 board. */
    private const MAX_SCORE = 193;

    public function album(Request $request): JsonResponse
    {
        $rows = DB::table('messages')->join('conversations', 'conversations.id', '=', 'messages.conversation_id')
            ->where('conversations.user_id', $request->user()->id)->where('messages.role', 'assistant')
            ->where('messages.content', 'like', '%](https://%')
            ->orderByDesc('messages.id')->limit(300)
            ->get(['messages.id', 'messages.conversation_id', 'messages.content', 'messages.created_at']);
        $pictures = [];
        foreach ($rows as $row) {
            preg_match_all(self::PICTURE, (string) $row->content, $matches, PREG_SET_ORDER);
            // What it was drawn from, so «ألبومي» can be searched in English words too.
            $prompt = preg_match('/\[\[DREW:\d{1,7}:([^\]\n]{1,2000})\]\]/u', (string) $row->content, $drew) === 1 ? $drew[1] : '';
            $said = mb_substr(trim((string) preg_replace(['/!\[[^\]\n]*\]\([^)\s]*\)/u', '/\[\[[^\]]*\]\]/u'], '', (string) $row->content)), 0, 160);
            foreach ($matches as $match) {
                $pictures[] = [
                    'url' => $match[2], 'title' => $match[1], 'drawn' => str_contains($match[2], '/api/v1/pictures/'),
                    'ad' => str_starts_with($match[1], 'AD::'), 'prompt' => mb_substr($prompt, 0, 300), 'text' => $said,
                    'conversation_id' => $row->conversation_id, 'message_id' => $row->id, 'created_at' => $row->created_at,
                ];
            }
        }

        return response()->json(['data' => array_slice($pictures, 0, 200)]);
    }

    public function score(Request $request): JsonResponse
    {
        $score = (int) $request->validate(['score' => ['required', 'integer', 'min:1', 'max:'.self::MAX_SCORE]])['score'];
        $week = self::week();
        $userId = (int) $request->user()->id;
        $best = DB::table('snake_scores')->where('week', $week)->where('user_id', $userId)->value('best');
        if ($best === null) {
            DB::table('snake_scores')->insertOrIgnore(['user_id' => $userId, 'week' => $week, 'best' => $score, 'created_at' => now(), 'updated_at' => now()]);
        } elseif ($score > (int) $best) {
            DB::table('snake_scores')->where('week', $week)->where('user_id', $userId)->update(['best' => $score, 'updated_at' => now()]);
        }

        return $this->board($request);
    }

    public function board(Request $request): JsonResponse
    {
        $week = self::week();
        $top = DB::table('snake_scores')->join('users', 'users.id', '=', 'snake_scores.user_id')
            ->where('week', $week)->orderByDesc('best')->orderBy('snake_scores.updated_at')->limit(10)
            ->get(['snake_scores.user_id', 'snake_scores.best', 'users.name']);
        $userId = (int) $request->user()->id;
        $mine = DB::table('snake_scores')->where('week', $week)->where('user_id', $userId)->value('best');
        $rank = $mine === null ? null : DB::table('snake_scores')->where('week', $week)->where('best', '>', $mine)->count() + 1;

        return response()->json(['data' => [
            'week' => $week,
            'prize' => (int) config('chatflex.images.snake_prize'),
            'top' => $top->map(fn ($row, $i) => ['rank' => $i + 1, 'name' => self::shortName((string) $row->name), 'score' => (int) $row->best, 'me' => (int) $row->user_id === $userId])->values(),
            'mine' => $mine === null ? null : ['rank' => $rank, 'score' => (int) $mine],
        ]]);
    }

    public static function week(?\DateTimeInterface $at = null): string
    {
        return ($at === null ? now('Africa/Tripoli') : Carbon::instance($at)->setTimezone('Africa/Tripoli'))->format('o\WW');
    }

    /** First name and the first letter of the next, so players are not fully named. */
    private static function shortName(string $name): string
    {
        $parts = preg_split('/\s+/u', trim($name)) ?: [];
        $first = mb_substr($parts[0] ?? 'لاعب', 0, 14);

        return isset($parts[1]) ? $first.' '.mb_substr($parts[1], 0, 1).'.' : $first;
    }
}
