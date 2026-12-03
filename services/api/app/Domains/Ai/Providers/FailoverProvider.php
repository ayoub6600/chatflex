<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * Tries the active provider first, then each fallback in order, so one provider being down
 * does not stop customers. It reports the active provider's id, which admission and limits use.
 */
final class FailoverProvider implements AiProvider
{
    /** @param list<AiProvider> $fallbacks */
    public function __construct(private readonly AiProvider $primary, private readonly array $fallbacks) {}

    public function id(): string
    {
        return $this->primary->id();
    }

    public function models(): array
    {
        return $this->primary->models();
    }

    public function respond(AiRequest $request): AiResult
    {
        $failure = null;
        foreach ([$this->primary, ...$this->fallbacks] as $provider) {
            try {
                $result = $provider->respond($request);

                return new AiResult(text: $result->text, model: $result->model, usage: $result->usage + ['served_by' => $provider->id()]);
            } catch (Throwable $exception) {
                Log::warning('AI provider failed; trying the next one.', ['provider' => $provider->id(), 'error' => $exception::class]);
                $failure = $exception;
            }
        }

        throw $failure;
    }
}
