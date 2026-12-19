<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Octopus\OctopusLook;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** «أخطبوطي»: the customer's own octopus: its name, colour, clothes, hat, glasses and style. */
class OctopusController extends Controller
{
    public function __construct(private readonly OctopusLook $looks) {}

    public function show(Request $request): JsonResponse
    {
        return response()->json(['data' => $this->looks->get($request->user()), 'options' => OctopusLook::OPTIONS])
            ->header('Cache-Control', 'no-store');
    }

    public function update(Request $request): JsonResponse
    {
        $data = $request->validate(OctopusLook::rules());

        return response()->json(['data' => $this->looks->save($request->user(), $data), 'options' => OctopusLook::OPTIONS]);
    }
}
