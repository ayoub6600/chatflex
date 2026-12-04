<?php

namespace App\Http\Controllers;

use App\Domains\Ai\Speech\Pronouncer;
use App\Domains\Ai\Speech\SpeechFactory;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Symfony\Component\HttpFoundation\Response;

/**
 * The owner's pronunciation dictionary: how written words should sound when
 * the assistant speaks Libyan Arabic.
 */
class AdminPronunciationController extends Controller
{
    public function index(): JsonResponse
    {
        return $this->noStore(['data' => DB::table('speech_pronunciations')->orderByDesc('id')->limit(Pronouncer::MAX_ENTRIES)
            ->get(['id', 'phrase', 'spoken', 'active', 'updated_at'])->map(fn ($row) => $this->shape($row))]);
    }

    public function store(Request $request): JsonResponse
    {
        $data = $this->validated($request);
        abort_if(DB::table('speech_pronunciations')->count() >= Pronouncer::MAX_ENTRIES, 422, 'The pronunciation dictionary is full.');
        $ownerId = Auth::guard('web')->id();
        $id = DB::transaction(function () use ($data, $ownerId) {
            $id = DB::table('speech_pronunciations')->insertGetId([
                'phrase' => $data['phrase'], 'spoken' => $data['spoken'], 'active' => $data['active'] ?? true,
                'created_by' => $ownerId, 'updated_by' => $ownerId, 'created_at' => now(), 'updated_at' => now(),
            ]);
            $this->audit('speech.pronunciation.created', ['pronunciation_id' => $id]);

            return $id;
        });
        Pronouncer::forget();

        return $this->noStore(['data' => $this->find($id)], 201);
    }

    public function update(Request $request, int $id): JsonResponse
    {
        abort_unless(DB::table('speech_pronunciations')->where('id', $id)->exists(), 404);
        $data = $this->validated($request, $id);
        DB::transaction(function () use ($id, $data) {
            DB::table('speech_pronunciations')->where('id', $id)->update([
                'phrase' => $data['phrase'], 'spoken' => $data['spoken'], 'active' => $data['active'] ?? true,
                'updated_by' => Auth::guard('web')->id(), 'updated_at' => now(),
            ]);
            $this->audit('speech.pronunciation.updated', ['pronunciation_id' => $id]);
        });
        Pronouncer::forget();

        return $this->noStore(['data' => $this->find($id)]);
    }

    public function destroy(int $id): JsonResponse
    {
        abort_unless(DB::table('speech_pronunciations')->where('id', $id)->exists(), 404);
        DB::transaction(function () use ($id) {
            DB::table('speech_pronunciations')->where('id', $id)->delete();
            $this->audit('speech.pronunciation.deleted', ['pronunciation_id' => $id]);
        });
        Pronouncer::forget();

        return $this->noStore(['data' => ['id' => $id, 'deleted' => true]]);
    }

    /** Shows how a sentence will be read, and plays it when a natural voice is configured. */
    public function preview(Request $request, Pronouncer $pronouncer, SpeechFactory $factory): Response
    {
        $data = $request->validate([
            'text' => ['required', 'string', 'min:1', 'max:300'],
            'audio' => ['sometimes', 'boolean'],
        ]);
        $spoken = $pronouncer->apply(trim($data['text']));
        if (! ($data['audio'] ?? false)) {
            return $this->noStore(['data' => ['text' => trim($data['text']), 'spoken' => $spoken]]);
        }
        $speech = $factory->make('premium');
        if ($speech === null) {
            return $this->noStore(['code' => 'speech_unavailable'], 503);
        }
        try {
            $audio = $speech->render($spoken, 'warm');
        } catch (\Throwable) {
            return $this->noStore(['code' => 'speech_failed'], 503);
        }

        return response($audio, 200, [
            'Content-Type' => $speech->mimeType(), 'Cache-Control' => 'no-store', 'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    /** @return array{phrase: string, spoken: string, active?: bool} */
    private function validated(Request $request, ?int $id = null): array
    {
        $request->merge([
            'phrase' => is_string($request->input('phrase')) ? trim(preg_replace('/\s+/u', ' ', $request->input('phrase')) ?? '') : $request->input('phrase'),
            'spoken' => is_string($request->input('spoken')) ? trim(preg_replace('/\s+/u', ' ', $request->input('spoken')) ?? '') : $request->input('spoken'),
        ]);

        return $request->validate([
            'phrase' => ['required', 'string', 'min:1', 'max:120', Rule::unique('speech_pronunciations', 'phrase')->ignore($id)],
            'spoken' => ['required', 'string', 'min:1', 'max:240'],
            'active' => ['sometimes', 'boolean'],
        ]);
    }

    /** @return array<string, mixed> */
    private function find(int $id): array
    {
        return $this->shape(DB::table('speech_pronunciations')->where('id', $id)->first(['id', 'phrase', 'spoken', 'active', 'updated_at']));
    }

    /** @return array<string, mixed> */
    private function shape(object $row): array
    {
        return ['id' => (int) $row->id, 'phrase' => $row->phrase, 'spoken' => $row->spoken, 'active' => (bool) $row->active, 'updated_at' => $row->updated_at];
    }

    /** @param array<string, mixed> $details */
    private function audit(string $event, array $details): void
    {
        DB::table('admin_audit_events')->insert([
            'user_id' => Auth::guard('web')->id(), 'event' => $event, 'details' => json_encode($details), 'created_at' => now(),
        ]);
    }

    /** @param array<string, mixed> $payload */
    private function noStore(array $payload, int $status = 200): JsonResponse
    {
        return response()->json($payload, $status)->header('Cache-Control', 'no-store');
    }
}
