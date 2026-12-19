<?php

namespace App\Domains\Ai\Streaming;

use Illuminate\Support\Facades\Http;
use RuntimeException;

/** One OpenAI-style chat call that streams into ReplyStream when the app is listening. */
final class OpenAiChat
{
    /**
     * @param  array<string, mixed>  $payload
     * @return array{text: string, model: ?string, input: ?int, output: ?int, thinking: ?string}
     */
    public static function call(string $url, string $key, array $payload, int $timeout, ?float $firstTokenSeconds = null): array
    {
        $stream = app(ReplyStream::class);
        if (! $stream->active()) {
            $response = Http::withToken($key)->acceptJson()->connectTimeout(5)->timeout($timeout)->post($url, $payload + ['stream' => false]);
            $content = $response->json('choices.0.message.content');
            if (! $response->successful() || ! is_string($content) || trim($content) === '') {
                throw new RuntimeException('Provider failed with status '.$response->status().'.');
            }

            $reasoning = $response->json('choices.0.message.reasoning_content') ?? $response->json('choices.0.message.reasoning');

            return ['text' => $content, 'model' => $response->json('model'),
                'input' => $response->json('usage.prompt_tokens'), 'output' => $response->json('usage.completion_tokens'),
                'thinking' => is_string($reasoning) && trim($reasoning) !== '' ? $reasoning : null];
        }

        $response = Http::withToken($key)->withOptions(['stream' => true, 'read_timeout' => min($timeout, 20)])
            ->withHeaders(['Accept' => 'text/event-stream'])->connectTimeout(4)->timeout($timeout)
            ->post($url, $payload + ['stream' => true, 'stream_options' => ['include_usage' => true]]);
        if (! $response->successful()) {
            throw new RuntimeException('Provider failed with status '.$response->status().'.');
        }
        $body = $response->toPsrResponse()->getBody();
        $started = microtime(true);
        $buffer = '';
        $text = '';
        $reasoning = '';
        $model = null;
        $input = $output = null;
        while (! $body->eof()) {
            $buffer .= $body->read(2048);
            while (($line = strpos($buffer, "\n")) !== false) {
                $row = trim(substr($buffer, 0, $line));
                $buffer = substr($buffer, $line + 1);
                if (! str_starts_with($row, 'data:')) {
                    continue;
                }
                $json = trim(substr($row, 5));
                if ($json === '[DONE]') {
                    break 2;
                }
                $chunk = json_decode($json, true);
                if (! is_array($chunk)) {
                    continue;
                }
                if (isset($chunk['error'])) {
                    throw new RuntimeException('Provider stream error.');
                }
                $model = is_string($chunk['model'] ?? null) ? $chunk['model'] : $model;
                $input = $chunk['usage']['prompt_tokens'] ?? $input;
                $output = $chunk['usage']['completion_tokens'] ?? $output;
                // A thinking model reasons first: the app shows its thoughts live meanwhile.
                $thought = $chunk['choices'][0]['delta']['reasoning_content'] ?? $chunk['choices'][0]['delta']['reasoning'] ?? null;
                if (is_string($thought) && $thought !== '') {
                    $reasoning .= $thought;
                    if ($text === '') {
                        $stream->thinking();
                        $stream->thought($thought);
                    }
                }
                $piece = $chunk['choices'][0]['delta']['content'] ?? null;
                if (is_string($piece) && $piece !== '') {
                    $text .= $piece;
                    $stream->delta($piece);
                }
            }
            // A slow free model: let the next provider answer instead of keeping the customer waiting.
            if ($text === '' && $firstTokenSeconds !== null && microtime(true) - $started > $firstTokenSeconds) {
                throw new RuntimeException('Provider was too slow to start.');
            }
        }
        if (trim($text) === '') {
            throw new RuntimeException('Provider returned an empty reply.');
        }

        return ['text' => $text, 'model' => $model, 'input' => is_int($input) ? $input : null, 'output' => is_int($output) ? $output : null,
            'thinking' => trim($reasoning) !== '' ? $reasoning : null];
    }
}
