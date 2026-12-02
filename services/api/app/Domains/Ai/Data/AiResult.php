<?php

namespace App\Domains\Ai\Data;

final readonly class AiResult
{
    /** @param array<string, mixed> $usage */
    public function __construct(
        public string $text,
        public string $model,
        public array $usage = [],
    ) {}
}
