<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Files\DocumentReader;
use App\Domains\Study\StudyBank;
use App\Domains\Study\StudyCoach;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use RuntimeException;
use Throwable;

/**
 * «بنك امتحانات الشهادة»: students browse real past papers the owner checked; the owner adds
 * a paper from photos, a file or text, fixes the copied questions, then publishes it.
 */
final class StudyBankController extends Controller
{
    private const IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'];

    public function index(Request $request): JsonResponse
    {
        $data = $request->validate([
            'subject' => ['nullable', Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'grade' => ['nullable', Rule::in(array_keys(StudyBank::GRADES))],
        ]);
        $papers = DB::table('study_bank_papers')->where('status', 'published')
            ->when($data['subject'] ?? null, fn ($q, $s) => $q->where('subject', $s))
            ->when($data['grade'] ?? null, fn ($q, $g) => $q->where('grade', $g))
            ->orderByDesc('year')->orderBy('session')->limit(200)->get();
        $tried = DB::table('study_quizzes')->where('user_id', $request->user()->id)->whereNotNull('bank_paper_id')
            ->whereNotNull('finished_at')->groupBy('bank_paper_id')->selectRaw('bank_paper_id, max(100 * score / total) as best')->pluck('best', 'bank_paper_id');

        return response()->json(['data' => [
            'grades' => collect(StudyBank::GRADES)->map(fn ($name, $id) => ['id' => $id, 'name' => $name])->values(),
            'papers' => $papers->map(fn ($p) => $this->summary($p) + ['best' => isset($tried[$p->id]) ? (int) $tried[$p->id] : null])->values(),
        ]]);
    }

    public function show(Request $request, int $id): JsonResponse
    {
        $paper = DB::table('study_bank_papers')->where('status', 'published')->find($id) ?? abort(404);

        return response()->json(['data' => $this->payload($paper)]);
    }

    /** Owner: every paper, drafts first. */
    public function adminIndex(Request $request): JsonResponse
    {
        $this->owner($request);
        $papers = DB::table('study_bank_papers')->orderByRaw("status = 'draft' desc")->latest('id')->limit(300)->get();

        return response()->json(['data' => $papers->map(fn ($p) => $this->summary($p))->values()]);
    }

    public function adminShow(Request $request, int $id): JsonResponse
    {
        $this->owner($request);

        return response()->json(['data' => $this->payload(DB::table('study_bank_papers')->find($id) ?? abort(404))]);
    }

    /** Owner: a copy of a real paper → its questions copied out word for word, as a draft. */
    public function store(Request $request, StudyBank $bank): JsonResponse
    {
        $this->owner($request);
        $data = $request->validate([
            'subject' => ['required', Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'grade' => ['required', Rule::in(array_keys(StudyBank::GRADES))],
            'track' => ['nullable', Rule::in(array_keys(StudyBank::TRACKS))],
            'year' => ['required', 'integer', 'min:1990', 'max:'.((int) now()->year)],
            'session' => ['required', Rule::in(array_keys(StudyBank::SESSIONS))],
            'source' => ['required', 'string', 'min:3', 'max:300'],
            'text' => ['nullable', 'string', 'max:30000'],
            'photos' => ['sometimes', 'array', 'max:8'],
            'photos.*' => ['file', 'max:6144'],
            'document' => ['sometimes', 'file', 'max:10240'],
        ]);
        $photos = [];
        foreach ($request->file('photos', []) as $file) {
            $bytes = (string) file_get_contents($file->getRealPath());
            $mime = (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
            if (! in_array($mime, self::IMAGE_TYPES, true)) {
                return response()->json(['code' => 'image_invalid', 'message' => 'الصور لازم تكون JPEG ولا PNG ولا WebP.'], 422);
            }
            $photos[] = ['mime' => $mime, 'bytes' => $bytes];
        }
        $text = (string) ($data['text'] ?? '');
        if ($request->hasFile('document')) {
            $bytes = (string) file_get_contents($request->file('document')->getRealPath());
            $mime = (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
            $read = is_string($mime) ? app(DocumentReader::class)->read($bytes, $mime) : null;
            if ($read === null) {
                return response()->json(['code' => 'document_invalid', 'message' => 'ما قدرناش نقرا الملف. صوّر الورقة وابعتها كصور.'], 422);
            }
            $text = trim($text."\n\n".$read['text']);
        }
        try {
            $questions = $bank->extract($data['subject'], $photos, $text);
        } catch (Throwable $e) {
            if (! $e instanceof RuntimeException) {
                report($e);
            }

            return response()->json(['code' => 'bank_unreadable', 'message' => 'ما قدرناش نقرا أسئلة الورقة. صوّرها بوضوح ولا الصق النص.'], 422);
        }
        $id = DB::table('study_bank_papers')->insertGetId([
            'subject' => $data['subject'], 'grade' => $data['grade'], 'track' => $data['track'] ?? null, 'year' => $data['year'],
            'session' => $data['session'], 'source' => trim($data['source']),
            'title' => StudyBank::title($data['subject'], $data['grade'], $data['track'] ?? null, (int) $data['year'], $data['session']),
            'questions' => json_encode($questions, JSON_UNESCAPED_UNICODE), 'status' => 'draft', 'created_by' => $request->user()->id,
            'created_at' => now(), 'updated_at' => now(),
        ]);

        return response()->json(['data' => $this->payload(DB::table('study_bank_papers')->find($id))], 201);
    }

    /** Owner: fix the copied questions and publish (or hide) the paper. */
    public function update(Request $request, int $id): JsonResponse
    {
        $this->owner($request);
        $paper = DB::table('study_bank_papers')->find($id) ?? abort(404);
        $data = $request->validate([
            'questions' => ['sometimes', 'array', 'min:1', 'max:'.StudyBank::MAX_QUESTIONS],
            'questions.*' => ['string', 'min:3', 'max:2000'],
            'source' => ['sometimes', 'string', 'min:3', 'max:300'],
            'status' => ['sometimes', Rule::in(['draft', 'published'])],
        ]);
        DB::table('study_bank_papers')->where('id', $paper->id)->update(array_filter([
            'questions' => isset($data['questions']) ? json_encode(array_values(array_map('trim', $data['questions'])), JSON_UNESCAPED_UNICODE) : null,
            'source' => isset($data['source']) ? trim($data['source']) : null,
            'status' => $data['status'] ?? null,
        ], fn ($v) => $v !== null) + ['updated_at' => now()]);

        return response()->json(['data' => $this->payload(DB::table('study_bank_papers')->find($paper->id))]);
    }

    public function destroy(Request $request, int $id): JsonResponse
    {
        $this->owner($request);
        DB::table('study_bank_papers')->where('id', $id)->delete();

        return response()->json(['data' => ['deleted' => true]]);
    }

    private function owner(Request $request): void
    {
        abort_unless((bool) $request->user()->is_admin, 403);
    }

    /** @return array<string, mixed> */
    private function summary(object $paper): array
    {
        return ['id' => $paper->id, 'subject' => $paper->subject, 'grade' => $paper->grade, 'track' => $paper->track,
            'year' => (int) $paper->year, 'session' => $paper->session, 'title' => $paper->title, 'source' => $paper->source,
            'status' => $paper->status, 'questions_count' => count(json_decode((string) $paper->questions, true) ?: [])];
    }

    /** @return array<string, mixed> */
    private function payload(object $paper): array
    {
        return $this->summary($paper) + ['questions' => json_decode((string) $paper->questions, true) ?: []];
    }
}
