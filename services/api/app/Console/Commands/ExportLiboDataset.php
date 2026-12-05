<?php

namespace App\Console\Commands;

use App\Domains\Libo\PiiScrubber;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Schema;

/**
 * Builds Libo's training files from what the owner taught ChatFlex.
 *
 * Read-only: it never writes to the database. By default it exports owner-authored data only
 * (dialect lessons, rules, the owner's own chat style, pronunciations). Text written by
 * customers (escalated questions, rated replies) is added only with --with-customer-text,
 * and is always passed through PiiScrubber first.
 *
 * Output (JSON Lines, ready for Unsloth / MLX LoRA fine-tuning):
 *   sft.jsonl         {"messages":[system,user,assistant], "source": ...}
 *   preference.jsonl  {"prompt", "chosen", "rejected", "source"}   (needs --with-customer-text)
 *   lexicon.jsonl     {"phrase", "meaning", "source"}
 *   style.jsonl       {"text", "mood"}  the owner's own sentences (typed, or spoken in Gemini Live), for dialect style
 *   rules.jsonl       {"rule"}
 *   pronunciations.jsonl {"phrase", "spoken"}
 *   stats.json        counts per file
 */
#[Signature('libo:export {--out= : Output folder (default storage/app/libo/<date>)} {--with-customer-text : Also export scrubbed customer questions and rated replies}')]
#[Description('Export anonymized ChatFlex teaching data as training files for the Libo model')]
class ExportLiboDataset extends Command
{
    public const SYSTEM = 'أنت ليبو، مساعد ذكي يتكلم باللهجة الليبية بطريقة طبيعية ومحترمة.';

    /** @var array<string, list<array<string, mixed>>> */
    private array $rows = [];

    public function handle(): int
    {
        $out = (string) ($this->option('out') ?: storage_path('app/libo/'.now()->format('Y-m-d_His')));
        $withCustomer = (bool) $this->option('with-customer-text');
        $scrubber = new PiiScrubber($this->knownNames());

        $this->lessons($scrubber, $withCustomer);
        $this->styleSamples($scrubber);
        $this->ownerLiveSpeech($scrubber);
        $this->pronunciations();
        if ($withCustomer) {
            $this->escalations($scrubber);
            $this->ratedReplies($scrubber);
        }

        File::ensureDirectoryExists($out);
        $stats = ['exported_at' => now()->toIso8601String(), 'with_customer_text' => $withCustomer, 'files' => []];
        foreach (['sft', 'preference', 'lexicon', 'style', 'rules', 'pronunciations'] as $file) {
            $lines = array_map(fn ($row) => json_encode($row, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), $this->rows[$file] ?? []);
            File::put($out.'/'.$file.'.jsonl', $lines === [] ? '' : implode("\n", $lines)."\n");
            $stats['files'][$file] = count($lines);
        }
        File::put($out.'/stats.json', json_encode($stats, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE)."\n");

        foreach ($stats['files'] as $file => $count) {
            $this->line(str_pad($file, 16).$count);
        }
        $this->info('Libo dataset written to '.$out);

        return self::SUCCESS;
    }

    /** Every account name, so a name typed inside any text is masked. */
    private function knownNames(): \Generator
    {
        foreach (DB::table('users')->select('name')->cursor() as $user) {
            yield (string) $user->name;
        }
    }

    private function lessons(PiiScrubber $scrubber, bool $withCustomer): void
    {
        if (! Schema::hasTable('dialect_lessons')) {
            return;
        }
        foreach (DB::table('dialect_lessons')->where('active', true)->orderBy('id')->cursor() as $lesson) {
            $guidance = $scrubber->scrub((string) $lesson->guidance);
            if ($lesson->source === 'rule') {
                $this->add('rules', ['rule' => $guidance]);

                continue;
            }
            // Escalation lessons start from a customer's message, so they count as customer text.
            if ($lesson->source === 'escalation' && ! $withCustomer) {
                continue;
            }
            $phrase = $scrubber->scrub((string) $lesson->phrase);
            if ($scrubber->isUseless($phrase) || $scrubber->isUseless($guidance)) {
                continue;
            }
            $source = 'lesson:'.$lesson->source;
            $this->add('lexicon', ['phrase' => $phrase, 'meaning' => $guidance, 'source' => $source]);
            $this->add('sft', $this->chat('شن معنى «'.$phrase.'» باللهجة الليبية؟', $guidance, $source));
        }
    }

    private function styleSamples(PiiScrubber $scrubber): void
    {
        if (! Schema::hasTable('owner_style_samples')) {
            return;
        }
        foreach (DB::table('owner_style_samples')->where('active', true)->orderBy('id')->cursor() as $sample) {
            $text = $scrubber->scrub((string) $sample->text);
            if (! $scrubber->isUseless($text)) {
                $this->add('style', ['text' => $text, 'mood' => (string) $sample->mood]);
            }
        }
    }

    /**
     * What the owner said out loud in Gemini Live calls (their own words only).
     * Gemini's replies are never exported: Google's terms forbid using them to build a competing model.
     */
    private function ownerLiveSpeech(PiiScrubber $scrubber): void
    {
        if (! Schema::hasTable('live_sessions')) {
            return;
        }
        $rows = DB::table('live_sessions as l')->join('users as u', 'u.id', '=', 'l.user_id')
            ->where('u.is_admin', true)->whereNotNull('l.transcript')->orderBy('l.id')->select(['l.transcript'])->cursor();
        foreach ($rows as $row) {
            foreach ((array) json_decode((string) $row->transcript, true) as $turn) {
                if (! is_array($turn) || ($turn['role'] ?? null) !== 'user') {
                    continue;
                }
                $text = $scrubber->scrub((string) ($turn['text'] ?? ''));
                if (! $scrubber->isUseless($text)) {
                    $this->add('style', ['text' => $text, 'mood' => 'spoken']);
                }
            }
        }
    }

    private function pronunciations(): void
    {
        if (! Schema::hasTable('speech_pronunciations')) {
            return;
        }
        foreach (DB::table('speech_pronunciations')->where('active', true)->orderBy('id')->cursor() as $row) {
            $this->add('pronunciations', ['phrase' => (string) $row->phrase, 'spoken' => (string) $row->spoken]);
        }
    }

    /** A customer question the AI did not understand, and the reply the owner sent instead. */
    private function escalations(PiiScrubber $scrubber): void
    {
        if (! Schema::hasTable('ai_escalations')) {
            return;
        }
        $rows = DB::table('ai_escalations as e')->join('messages as r', 'r.id', '=', 'e.reply_message_id')
            ->where('e.status', 'answered')->orderBy('e.id')->select(['e.id', 'e.question', 'r.content as reply'])->cursor();
        foreach ($rows as $row) {
            $question = $scrubber->scrub((string) $row->question);
            $reply = $scrubber->scrub((string) $row->reply);
            if (! $scrubber->isUseless($question) && ! $scrubber->isUseless($reply)) {
                $this->add('sft', $this->chat($question, $reply, 'escalation'));
            }
        }
    }

    /** 👍 replies become examples; a 👎 reply that the owner then corrected becomes a preference pair. */
    private function ratedReplies(PiiScrubber $scrubber): void
    {
        if (! Schema::hasTable('message_feedback')) {
            return;
        }
        $rows = DB::table('message_feedback as f')->join('messages as a', 'a.id', '=', 'f.message_id')
            ->leftJoin('ai_escalations as e', 'e.id', '=', 'f.escalation_id')
            ->leftJoin('messages as fix', 'fix.id', '=', 'e.reply_message_id')
            ->orderBy('f.id')->select(['f.rating', 'a.id as assistant_id', 'a.conversation_id', 'a.content as reply', 'fix.content as fixed'])->cursor();
        foreach ($rows as $row) {
            $prompt = DB::table('messages')->where('conversation_id', $row->conversation_id)->where('id', '<', $row->assistant_id)
                ->where('role', 'user')->orderByDesc('id')->value('content');
            if ($prompt === null) {
                continue;
            }
            $prompt = $scrubber->scrub((string) $prompt);
            $reply = $scrubber->scrub((string) $row->reply);
            if ($scrubber->isUseless($prompt) || $scrubber->isUseless($reply)) {
                continue;
            }
            if ((int) $row->rating > 0) {
                $this->add('sft', $this->chat($prompt, $reply, 'thumbs_up'));
            } elseif ($row->fixed !== null) {
                $fixed = $scrubber->scrub((string) $row->fixed);
                if (! $scrubber->isUseless($fixed)) {
                    $this->add('preference', ['prompt' => $prompt, 'chosen' => $fixed, 'rejected' => $reply, 'source' => 'thumbs_down_fixed']);
                }
            }
        }
    }

    /** @return array<string, mixed> */
    private function chat(string $user, string $assistant, string $source): array
    {
        return ['messages' => [
            ['role' => 'system', 'content' => self::SYSTEM],
            ['role' => 'user', 'content' => $user],
            ['role' => 'assistant', 'content' => $assistant],
        ], 'source' => $source];
    }

    /** @param  array<string, mixed>  $row */
    private function add(string $file, array $row): void
    {
        $this->rows[$file][] = $row;
    }
}
