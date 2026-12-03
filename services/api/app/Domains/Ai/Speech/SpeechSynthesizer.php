<?php

namespace App\Domains\Ai\Speech;

interface SpeechSynthesizer
{
    /** Stable id stored with each render, so a changed voice never replays old audio. */
    public function profile(): string;

    public function voice(): string;

    public function available(): bool;

    /** MIME type of the audio returned by render(). */
    public function mimeType(): string;

    /** @param  'warm'|'happy'|'sad'|'calm'  $tone */
    public function render(string $text, string $tone = 'warm'): string;
}
