<?php

namespace App\Domains\Ai\Contracts;

use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;

interface AiProvider
{
    public function id(): string;

    /** @return array<int, array<string, mixed>> */
    public function models(): array;

    public function respond(AiRequest $request): AiResult;
}
