<?php

namespace App\Domains\Ai\Speech;

final class SpeechFactory
{
    /**
     * The configured natural voice, or null when the app should use the phone's
     * own voice. $tier picks the GPU ('premium') or the free servers ('standard')
     * for our own voice; hosted voices ignore it. Subscribers can get a
     * different provider (CHATFLEX_SPEECH_PREMIUM_PROVIDER), for example our
     * own GPU voice while everyone else hears Gemini.
     */
    public function make(string $tier = 'standard'): ?SpeechSynthesizer
    {
        $provider = config('chatflex.speech.provider');
        if ($tier === 'premium' && filled(config('chatflex.speech.premium_provider'))) {
            $premium = $this->provider(config('chatflex.speech.premium_provider'), $tier);
            if ($premium?->available()) {
                return $premium;
            }
        }
        $speech = $this->provider($provider, $tier);

        return $speech?->available() ? $speech : null;
    }

    private function provider(mixed $name, string $tier): ?SpeechSynthesizer
    {
        return match ($name) {
            'chatterbox' => app(ChatterboxSpeech::class)->forTier($tier),
            'azure' => app(AzureSpeech::class),
            'gemini' => app(GeminiSpeech::class),
            default => null,
        };
    }
}
