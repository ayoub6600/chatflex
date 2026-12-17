<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Dictation\Dictation;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use RuntimeException;
use Throwable;

/** Voice typing in the message box: which engine, one phrase to text, the final fix, and customers' own fixes. */
class DictationController extends Controller
{
    private const ERRORS = [
        'dictation_unavailable' => [503, 'الإملاء القوي مش متاح توّا، نكمّلو بإملاء التلفون.'],
        'dictation_limit' => [429, 'كمّلت دقايق الإملاء متاع اليوم، نكمّلو بإملاء التلفون.'],
        'dictation_busy' => [429, 'الضغط عالي شوية، نكمّلو بإملاء التلفون.'],
        'dictation_failed' => [502, 'ما قدرناش نسمعو المقطع هذا.'],
        'audio_invalid' => [422, 'المقطع لازم يكون صوت.'],
    ];

    public function show(Request $request, Dictation $dictation): JsonResponse
    {
        $user = $request->user();
        $left = $dictation->secondsLeft($user);

        return response()->json(['data' => [
            'engine' => $left === 0 ? null : $dictation->engine($user),
            'polish' => $dictation->polishes(),
            'seconds_left' => $left,
        ]])->header('Cache-Control', 'no-store');
    }

    public function transcribe(Request $request, Dictation $dictation): JsonResponse
    {
        $data = $request->validate([
            'audio' => ['required', 'file', 'max:'.intdiv(Dictation::MAX_BYTES, 1024)],
            'language' => ['nullable', 'string', 'in:ar,en'],
            'before' => ['nullable', 'string', 'max:2000'],
            // An early look at a phrase still being spoken: not counted, the final one is.
            'partial' => ['sometimes', 'boolean'],
        ]);
        $user = $request->user();
        $left = $dictation->secondsLeft($user);
        if ($left === 0) {
            return $this->error('dictation_limit');
        }
        $bytes = (string) file_get_contents($request->file('audio')->getRealPath());
        $mime = (string) (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
        if (! str_starts_with($mime, 'audio/')) {
            return $this->error('audio_invalid');
        }
        try {
            $text = $dictation->transcribe($user, $bytes, $mime, $data['language'] ?? 'ar', $data['before'] ?? '');
        } catch (RuntimeException $e) {
            if (! isset(self::ERRORS[$e->getMessage()])) {
                report($e);
            }

            return $this->error(isset(self::ERRORS[$e->getMessage()]) ? $e->getMessage() : 'dictation_failed');
        } catch (Throwable $e) {
            report($e);

            return $this->error('dictation_failed');
        }
        if (! ($data['partial'] ?? false)) {
            $dictation->spend($user, $this->seconds($bytes, $mime));
        }

        return response()->json(['data' => ['text' => $text]]);
    }

    public function polish(Request $request, Dictation $dictation): JsonResponse
    {
        $data = $request->validate([
            'text' => ['required', 'string', 'max:6000'],
            'phone' => ['nullable', 'string', 'max:6000'],
        ]);

        return response()->json(['data' => $dictation->polish($data['text'], $data['phone'] ?? '')]);
    }

    /** The customer fixed a word right after dictating it. */
    public function learn(Request $request, Dictation $dictation): JsonResponse
    {
        $data = $request->validate([
            'heard' => ['required', 'string', 'max:120'],
            'written' => ['required', 'string', 'max:120'],
        ]);
        $dictation->learn($request->user(), $data['heard'], $data['written']);

        return response()->json(['data' => ['saved' => true]]);
    }

    /** A WAV's length from its size (16 kHz mono 16-bit = 32,000 bytes a second). */
    private function seconds(string $bytes, string $mime): int
    {
        if (str_contains($mime, 'wav') && strlen($bytes) > 44) {
            $unpacked = unpack('V', substr($bytes, 28, 4));
            $rate = is_array($unpacked) ? (int) $unpacked[1] : 0;

            return (int) ceil((strlen($bytes) - 44) / max(1, $rate ?: 32000));
        }

        return (int) ceil(strlen($bytes) / 4000);
    }

    private function error(string $code): JsonResponse
    {
        [$status, $message] = self::ERRORS[$code];

        return response()->json(['code' => $code, 'message' => $message], $status);
    }
}
