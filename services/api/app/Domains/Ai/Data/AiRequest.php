<?php

namespace App\Domains\Ai\Data;

final readonly class AiRequest
{
    /** @param array<string, mixed> $context */
    public function __construct(
        public string $message,
        public ?string $model = null,
        public array $context = [],
    ) {}
}
