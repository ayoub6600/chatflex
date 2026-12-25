<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Links\CurrentLocation;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

/** «استعمل موقعي الحالي»: the phone shares where it is for a ride or a delivery. */
class LocationController extends Controller
{
    public function __construct(private readonly CurrentLocation $here) {}

    /** The app asks for a sharing page, then waits on `show`. */
    public function link(Request $request): JsonResponse
    {
        return response()->json(['data' => ['url' => $this->here->link($request->user())]], 201)->header('Cache-Control', 'no-store');
    }

    public function show(Request $request): JsonResponse
    {
        $point = $this->here->get($request->user());

        return response()->json(['data' => ['ready' => $point !== null, 'text' => $point['text'] ?? null]])->header('Cache-Control', 'no-store');
    }

    /** The page over the app. It says whose account gets the location and sends nothing before a tap. */
    public function page(string $token): Response
    {
        $owner = $this->here->owner($token);

        return response()->view('here', ['token' => $token, 'valid' => $owner !== null, 'name' => mb_substr(trim((string) $owner?->name), 0, 40)], $owner === null ? 410 : 200)
            ->header('Cache-Control', 'no-store')->header('Referrer-Policy', 'no-referrer')->header('X-Frame-Options', 'DENY');
    }

    public function store(Request $request, string $token): JsonResponse
    {
        $data = $request->validate(['lat' => ['required', 'numeric', 'between:-90,90'], 'lng' => ['required', 'numeric', 'between:-180,180']]);
        abort_unless($this->here->store($token, (float) $data['lat'], (float) $data['lng']), 410);

        return response()->json(['data' => ['saved' => true]], 201);
    }
}
