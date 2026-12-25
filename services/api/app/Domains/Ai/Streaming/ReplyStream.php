<?php

namespace App\Domains\Ai\Streaming;

use App\Domains\Safety\ContentSafety;
use App\Domains\Teaching\DialectTeacher;
use Closure;

/**
 * Carries the reply to the app word by word while the model is still writing.
 * Inactive (no sink) for the classic JSON endpoint, so providers answer in one piece there.
 */
final class ReplyStream
{
    private ?Closure $sink = null;

    private string $text = '';

    private bool $muted = false;

    private ?float $thinkingSentAt = null;

    /** Thoughts not sent yet: gathered so the app gets a few pieces a second, not one per token. */
    private string $thoughts = '';

    private float $thoughtsSentAt = 0.0;

    /** Another provider is waiting to answer if this one is slow. */
    public bool $fallbackReady = false;

    public function open(callable $sink): void
    {
        $this->sink = Closure::fromCallable($sink);
        $this->text = '';
        $this->muted = false;
        $this->thinkingSentAt = null;
        $this->thoughts = '';
        $this->thoughtsSentAt = 0.0;
    }

    public function active(): bool
    {
        return $this->sink !== null;
    }

    public function delta(string $piece): void
    {
        if ($this->sink === null || $piece === '' || $this->muted) {
            return;
        }
        $this->flushThoughts();
        $this->text .= $piece;
        // A question for the owner: the customer only ever sees the holding reply at the end.
        if (str_contains(mb_substr($this->text, 0, 60), DialectTeacher::ESCALATE_MARKER)) {
            $this->muted = true;

            return;
        }
        // App Store 1.2: a reply that turns objectionable is taken off the screen at once;
        // the saved reply (checked again at the end) replaces it.
        if (ContentSafety::local(ContentSafety::writtenSoFar($this->text), 'chat') !== null) {
            $this->muted = true;
            ($this->sink)(['reset' => true]);

            return;
        }
        ($this->sink)(['delta' => $piece]);
    }

    /**
     * The model is thinking before it writes: told to the app, and repeated every few seconds
     * so a long think never looks like a dead connection.
     */
    public function thinking(): void
    {
        $now = microtime(true);
        if ($this->sink === null || $this->text !== '' || ($this->thinkingSentAt !== null && $now - $this->thinkingSentAt < 8)) {
            return;
        }
        $this->thinkingSentAt = $now;
        ($this->sink)(['thinking' => true]);
    }

    /**
     * «تفكير عميق»: a piece of what the model is thinking, shown live above the reply as its steps.
     */
    public function thought(string $piece): void
    {
        if ($this->sink === null || $this->text !== '' || $piece === '') {
            return;
        }
        $this->thoughts .= $piece;
        if (microtime(true) - $this->thoughtsSentAt >= 0.35 || mb_strlen($this->thoughts) > 400) {
            $this->flushThoughts();
        }
    }

    private function flushThoughts(): void
    {
        if ($this->sink === null || $this->thoughts === '') {
            return;
        }
        $piece = $this->thoughts;
        $this->thoughts = '';
        $this->thoughtsSentAt = microtime(true);
        ($this->sink)(['thought' => $piece]);
    }

    /**
     * Runs work that must not reach the app (a model's private note), then streams again.
     *
     * @template T
     *
     * @param  callable(): T  $work
     * @return T
     */
    public function quietly(callable $work): mixed
    {
        [$sink, $fallbackReady] = [$this->sink, $this->fallbackReady];
        $this->sink = null;
        try {
            return $work();
        } finally {
            [$this->sink, $this->fallbackReady] = [$sink, $fallbackReady];
        }
    }

    /** The provider failed half way: the app clears what it showed and waits for the next one. */
    public function reset(): void
    {
        if ($this->sink !== null && ($this->text !== '' || $this->thoughtsSentAt > 0)) {
            ($this->sink)(['reset' => true]);
        }
        $this->text = '';
        $this->thoughts = '';
        $this->thoughtsSentAt = 0.0;
        $this->muted = false;
    }
}
