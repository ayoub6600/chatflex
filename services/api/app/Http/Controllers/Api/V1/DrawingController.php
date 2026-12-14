<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Images\ImageDrawer;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\Response;

/**
 * Pictures the octopus drew. The 40-character token in the reply is the only key, so the app can
 * show the picture like any other image (no auth header) and poll its status while it is drawn.
 */
class DrawingController extends Controller
{
    public function show(string $token, ImageDrawer $drawer): Response
    {
        if ($drawer->status($token)['status'] !== 'ready') {
            return response()->json(['code' => 'drawing_not_ready'], 404);
        }

        return response(Storage::disk('local')->get(ImageDrawer::path($token)), 200, [
            'Content-Type' => 'image/jpeg', 'Cache-Control' => 'public, max-age=31536000, immutable',
        ]);
    }

    public function status(string $token, ImageDrawer $drawer): JsonResponse
    {
        return response()->json(['data' => $drawer->status($token)]);
    }
}
