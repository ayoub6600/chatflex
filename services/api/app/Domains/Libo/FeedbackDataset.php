<?php

namespace App\Domains\Libo;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Customer 👍 / 👎 ratings the owner approved, as Libo training rows.
 *
 * Only rows with review_status = approved are used. The "right" reply is, in order: the owner's
 * ideal_reply, the reply the owner sent when answering the 👎 question, or (for a 👍) the
 * assistant's own reply. Everything passes through PiiScrubber.
 *
 * Yields ['sft', row] chat examples, and ['preference', row] pairs when the right reply differs
 * from what the assistant said.
 */
class FeedbackDataset
{
    public const SYSTEM = 'أنت ليبو، مساعد ذكي يتكلم باللهجة الليبية بطريقة طبيعية ومحترمة.';

    /** @return \Generator<int, array{0: string, 1: array<string, mixed>}> */
    public static function rows(PiiScrubber $scrubber): \Generator
    {
        if (! Schema::hasTable('message_feedback')) {
            return;
        }
        $rows = DB::table('message_feedback as f')->join('messages as a', 'a.id', '=', 'f.message_id')
            ->leftJoin('ai_escalations as e', 'e.id', '=', 'f.escalation_id')
            ->leftJoin('messages as fix', 'fix.id', '=', 'e.reply_message_id')
            ->where('f.review_status', 'approved')->orderBy('f.id')
            ->select(['f.rating', 'f.ideal_reply', 'a.id as assistant_id', 'a.conversation_id', 'a.content as reply', 'fix.content as fixed'])->cursor();
        foreach ($rows as $row) {
            $prompt = self::promptFor((int) $row->conversation_id, (int) $row->assistant_id);
            $right = $row->ideal_reply ?? $row->fixed ?? ((int) $row->rating > 0 ? $row->reply : null);
            if ($prompt === null || $right === null) {
                continue;
            }
            $prompt = $scrubber->scrub($prompt);
            $reply = $scrubber->scrub((string) $row->reply);
            $right = $scrubber->scrub((string) $right);
            if ($scrubber->isUseless($prompt) || $scrubber->isUseless($right)) {
                continue;
            }
            $edited = trim($right) !== trim($reply);
            $source = (int) $row->rating > 0 ? ($edited ? 'thumbs_up_edited' : 'thumbs_up') : 'thumbs_down_fixed';
            yield ['sft', ['messages' => [
                ['role' => 'system', 'content' => self::SYSTEM],
                ['role' => 'user', 'content' => $prompt],
                ['role' => 'assistant', 'content' => $right],
            ], 'source' => $source]];
            if ($edited && ! $scrubber->isUseless($reply)) {
                yield ['preference', ['prompt' => $prompt, 'chosen' => $right, 'rejected' => $reply, 'source' => $source]];
            }
        }
    }

    /** The customer message the rated reply answered. */
    public static function promptFor(int $conversation, int $assistant): ?string
    {
        $text = DB::table('messages')->where('conversation_id', $conversation)->where('id', '<', $assistant)
            ->where('role', 'user')->orderByDesc('id')->value('content');

        return $text === null ? null : (string) $text;
    }
}
