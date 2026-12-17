<?php

namespace App\Http\Controllers;

use App\Domains\Dictation\Dictation;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;

/**
 * The owner's voice typing dictionary: what the engine writes wrong and how it should be
 * written, plus the fixes customers made themselves (waiting for the owner to switch them on).
 */
class AdminDictationWordsController extends Controller
{
    private const COLUMNS = ['id', 'heard', 'written', 'active', 'source', 'times', 'updated_at'];

    public function index(): JsonResponse
    {
        return $this->noStore(['data' => DB::table('dictation_words')->orderBy('active')->orderByDesc('times')->orderByDesc('id')
            ->limit(2000)->get(self::COLUMNS)->map(fn ($row) => $this->shape($row))]);
    }

    public function store(Request $request): JsonResponse
    {
        $data = $this->validated($request);
        $existing = DB::table('dictation_words')->where('heard', $data['heard'])->where('written', $data['written'])->value('id');
        if ($existing) {
            return $this->update($request, (int) $existing);
        }
        $id = DB::table('dictation_words')->insertGetId([
            'heard' => $data['heard'], 'written' => $data['written'], 'active' => $data['active'] ?? true,
            'source' => 'owner', 'user_id' => Auth::guard('web')->id(), 'created_at' => now(), 'updated_at' => now(),
        ]);
        $this->audit('dictation.word.created', ['word_id' => $id]);
        Dictation::forget();

        return $this->noStore(['data' => $this->find($id)], 201);
    }

    public function update(Request $request, int $id): JsonResponse
    {
        abort_unless(DB::table('dictation_words')->where('id', $id)->exists(), 404);
        $data = $this->validated($request);
        DB::table('dictation_words')->where('id', $id)->update([
            'heard' => $data['heard'], 'written' => $data['written'], 'active' => $data['active'] ?? true, 'updated_at' => now(),
        ]);
        $this->audit('dictation.word.updated', ['word_id' => $id]);
        Dictation::forget();

        return $this->noStore(['data' => $this->find($id)]);
    }

    public function destroy(int $id): JsonResponse
    {
        abort_unless(DB::table('dictation_words')->where('id', $id)->exists(), 404);
        DB::table('dictation_words')->where('id', $id)->delete();
        $this->audit('dictation.word.deleted', ['word_id' => $id]);
        Dictation::forget();

        return $this->noStore(['data' => ['id' => $id, 'deleted' => true]]);
    }

    /** @return array{heard: ?string, written: string, active?: bool} */
    private function validated(Request $request): array
    {
        $data = $request->validate([
            'heard' => ['nullable', 'string', 'max:120'],
            'written' => ['required', 'string', 'min:1', 'max:120'],
            'active' => ['sometimes', 'boolean'],
        ]);
        $heard = trim((string) ($data['heard'] ?? ''));
        $data['heard'] = $heard === '' ? null : $heard;
        $data['written'] = trim($data['written']);

        return $data;
    }

    /** @return array<string, mixed> */
    private function find(int $id): array
    {
        return $this->shape(DB::table('dictation_words')->where('id', $id)->first(self::COLUMNS));
    }

    /** @return array<string, mixed> */
    private function shape(object $row): array
    {
        return ['id' => (int) $row->id, 'heard' => $row->heard, 'written' => $row->written, 'active' => (bool) $row->active,
            'source' => $row->source, 'times' => (int) $row->times, 'updated_at' => $row->updated_at];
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
