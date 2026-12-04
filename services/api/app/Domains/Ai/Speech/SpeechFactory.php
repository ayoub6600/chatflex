<?php

namespace App\Domains\Ai\Speech;

final class SpeechFactory
{
    /**
     * The configured natural voice, or null when the app should use the phone's
     * own voice. $tier picks the GPU ('premium') or the free servers ('standard')
     * for our own voice; hosted voices ignore it.
     */
    public function make(string $tier = 'standard'): ?SpeechSynthesizer
    {
        $speech = match (config('chatflex.speech.provider')) {
            'chatterbox' => app(ChatterboxSpeech::class)->forTier($tier),
            'azure' => app(AzureSpeech::class),
            'gemini' => app(GeminiSpeech::class),
            default => null,
        };

        return $speech?->available() ? $speech : null;
    }
}
