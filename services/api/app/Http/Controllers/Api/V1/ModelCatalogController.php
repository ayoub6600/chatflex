<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Contracts\AiProvider;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;

class ModelCatalogController extends Controller
{
    public function __construct(private readonly AiProvider $provider) {}

    public function __invoke(): JsonResponse
    {
        return response()->json([
            'data' => $this->provider->models(),
            'meta' => [
                'provider' => $this->provider->id(),
                'live' => false,
            ],
        ]);
    }
}
