<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class DemoQuoteController extends Controller
{
    public function __invoke(Request $request): JsonResponse
    {
        abort_unless(app()->environment(['local', 'testing']), 404);

        $request->validate([
            'image' => ['required', 'image', 'mimes:jpg,jpeg,png,webp', 'max:5120'],
            'prompt' => ['required', 'string', 'max:2000'],
        ]);

        return response()->json(['data' => [
            'units' => 2,
            'currency' => 'demo_units',
            'provider' => 'mock',
            'message' => 'هذا تقدير تجريبي؛ لا يتم إرسال الصورة إلى مزود ذكاء اصطناعي.',
        ]]);
    }
}
