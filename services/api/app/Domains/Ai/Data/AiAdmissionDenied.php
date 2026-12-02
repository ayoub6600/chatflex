<?php

namespace App\Domains\Ai\Data;

final class AiAdmissionDenied extends \RuntimeException
{
    public function __construct(public readonly string $reason, public readonly int $status)
    {
        parent::__construct('AI request admission denied.');
    }
}
