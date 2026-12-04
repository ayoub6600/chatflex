<?php

namespace App\Domains\Ai\Speech;

final class SpeechFactory
{
    /** The configured natural voice, or null when the app should use the phone's own voice. */
    public function make(): ?SpeechSynthesizer
    {
        $speech = match (config('chatflex.speech.provider')) {
            'chatterbox' => app(ChatterboxSpeech::class),
            'azure' => app(AzureSpeech::class),
            'gemini' => app(GeminiSpeech::class),
            default => null,
        };

        return $speech?->available() ? $speech : null;
    }
}
