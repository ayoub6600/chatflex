<?php

namespace App\Domains\Teaching;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Learns the owner's Libyan way of speaking from their own chats.
 *
 * Only messages written by an admin account are kept, as style examples the assistant
 * imitates for everyone. Customers' messages are never captured. The owner can also teach
 * directly in chat with «تعلم: عبارة = معناها», which becomes a dialect lesson at once.
 */
final class OwnerLearning
{
    private const MAX_SAMPLES = 6;

    private const SCAN_LIMIT = 400;

    public function __construct(private readonly DialectTeacher $teacher) {}

    public const RULE_PHRASE = 'قاعدة عامة';

    /**
     * «تعلم: عبارة = معناها» teaches a phrase; «قاعدة: ...» adds a rule that applies to every reply.
     *
     * @return array{phrase: string, guidance: string, source: string}|null
     */
    public function command(string $message): ?array
    {
        // Detect the keyword without diacritics, but keep the owner's own text as written.
        $plain = preg_replace('/[\x{064B}-\x{065F}\x{0640}]/u', '', $message) ?? $message;
        $isRule = preg_match('/^\s*قاعد[ةه]\s*[:：]/u', $plain) === 1;
        if (! $isRule && preg_match('/^\s*(?:تعلم|علم)\s*[:：]/u', $plain) !== 1) {
            return null;
        }
        $body = trim((string) preg_replace('/^[^:：]*[:：]/u', '', $message, 1));
        if ($isRule) {
            return mb_strlen($body) >= 2 && mb_strlen($body) <= 2000
                ? ['phrase' => self::RULE_PHRASE, 'guidance' => $body, 'source' => 'rule'] : null;
        }
        $parts = explode('=', $body, 2);
        if (count($parts) !== 2) {
            return null;
        }
        $phrase = mb_substr(trim($parts[0]), 0, 500);
        $guidance = mb_substr(trim($parts[1]), 0, 2000);

        return mb_strlen($phrase) >= 2 && mb_strlen($guidance) >= 2 ? ['phrase' => $phrase, 'guidance' => $guidance, 'source' => 'owner_chat'] : null;
    }

    public function teach(int $ownerId, array $lesson): int
    {
        $id = DB::table('dialect_lessons')->insertGetId([
            'phrase' => $lesson['phrase'], 'guidance' => $lesson['guidance'], 'active' => true, 'source' => $lesson['source'],
            'created_by' => $ownerId, 'updated_by' => $ownerId, 'created_at' => now(), 'updated_at' => now(),
        ]);
        DB::table('admin_audit_events')->insert([
            'user_id' => $ownerId, 'event' => 'teaching.lesson.created', 'details' => json_encode(['lesson_id' => $id, 'via' => 'chat']), 'created_at' => now(),
        ]);

        return $id;
    }

    public static function confirmation(array $lesson): string
    {
        if ($lesson['source'] === 'rule') {
            return 'تمام، حفظت القاعدة: '.$lesson['guidance'].'. من توا نلتزم بيها في كل ردودي.';
        }

        return 'تمام، حفظتها: «'.$lesson['phrase'].'» = '.$lesson['guidance'].'. من توا نستعملها في ردودي مع الكل.';
    }

    /** Keeps an owner message as a style example when it carries enough real wording. */
    public function capture(int $ownerId, int $messageId, string $text, string $mood): void
    {
        $words = array_filter(explode(' ', $this->teacher->normalize($text)), fn ($word) => mb_strlen($word) >= 2);
        if (count($words) < 3 || ! Schema::hasTable('owner_style_samples')) {
            return;
        }
        DB::table('owner_style_samples')->insert([
            'user_id' => $ownerId, 'message_id' => $messageId, 'text' => mb_substr(trim($text), 0, 600),
            'mood' => $mood, 'active' => true, 'created_at' => now(), 'updated_at' => now(),
        ]);
    }

    /**
     * Picks owner examples that share words or mood with the message, then the newest ones.
     *
     * @return list<string>
     */
    public function samples(string $message, string $mood): array
    {
        if (! Schema::hasTable('owner_style_samples')) {
            return [];
        }
        $words = array_flip(array_filter(explode(' ', $this->teacher->normalize($message)), fn ($word) => mb_strlen($word) >= 2));
        $rows = DB::table('owner_style_samples')->where('active', true)->orderByDesc('id')->limit(self::SCAN_LIMIT)->get(['id', 'text', 'mood']);
        $scored = $rows->map(function ($row) use ($words, $mood) {
            $overlap = count(array_filter(explode(' ', $this->teacher->normalize($row->text)), fn ($word) => isset($words[$word])));

            return ['text' => $row->text, 'score' => $overlap + ($mood !== 'neutral' && $row->mood === $mood ? 2 : 0), 'id' => (int) $row->id];
        })->sortBy([['score', 'desc'], ['id', 'desc']])->take(self::MAX_SAMPLES);

        return $scored->pluck('text')->values()->all();
    }
}
