<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\NanoLibo\Dataset;
use App\Domains\NanoLibo\Versions;
use App\Http\Controllers\Controller;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\Response;

/** Files fal and our own GPU fetch by a signed address that expires; nobody can list or guess them. */
class NanoLiboFileController extends Controller
{
    public function lora(string $name): Response
    {
        return $this->file(Versions::FOLDER.'/'.$name.'.safetensors', 'application/octet-stream');
    }

    public function dataset(string $name): Response
    {
        return $this->file(Dataset::FOLDER.'/'.$name.'.zip', 'application/zip');
    }

    private function file(string $path, string $type): Response
    {
        abort_unless(Storage::disk('local')->exists($path), 404);

        return response()->file(Storage::disk('local')->path($path), ['Content-Type' => $type, 'Cache-Control' => 'private, no-store', 'X-Robots-Tag' => 'noindex']);
    }
}
