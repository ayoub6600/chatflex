<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Ai\Files\DocumentReader;
use App\Domains\Study\StudyCoach;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use RuntimeException;
use Throwable;

/** «وضع الدراسة»: practice exams marked on the server, and summaries of notes from photos. */
final class StudyController extends Controller
{
    private const ERRORS = [
        'quiz_unreadable' => ['ما قدرناش نجهز الامتحان المرة هذي. جرّب مرة ثانية ولا وضّح الموضوع أكثر.', 503],
        'summary_unreadable' => ['ما قدرناش نلخّص المرة هذي. جرّب مرة ثانية.', 503],
        'nothing_to_summarize' => ['ما لقيناش كلام كافي نلخّصه. صوّر الصفحات بوضوح ولا الصق النص.', 422],
        'photos_unavailable' => ['قراية الصور مش متاحة توا. الصق النص ولا ابعت ملف PDF.', 422],
        'no_mistakes' => ['ما عندكش أخطاء في المادة هذي. عفارم عليك! 👏', 422],
    ];

    private const IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'];

    /** The home of study mode: subjects, numbers, recent summaries and exams. */
    public function overview(Request $request, StudyCoach $coach): JsonResponse
    {
        $userId = $request->user()->id;
        $quizzes = DB::table('study_quizzes')->where('user_id', $userId);
        $finished = (clone $quizzes)->whereNotNull('finished_at');
        $bySubject = (clone $finished)->groupBy('subject')
            ->selectRaw('subject, count(*) as quizzes, sum(score) as right_answers, sum(total) as questions')->get()
            ->map(fn ($row) => ['subject' => $row->subject, 'quizzes' => (int) $row->quizzes,
                'percent' => (int) $row->questions > 0 ? (int) round(100 * (int) $row->right_answers / (int) $row->questions) : 0]);

        return response()->json(['data' => [
            'subjects' => collect(StudyCoach::SUBJECTS)->map(fn ($name, $id) => ['id' => $id, 'name' => $name])->values(),
            'grades' => collect(StudyCoach::GRADES)->map(fn ($name, $id) => ['id' => $id, 'name' => $name])->values(),
            'counts' => StudyCoach::COUNTS,
            'stats' => [
                'streak' => $coach->streak($userId),
                'quizzes' => (clone $finished)->count(),
                'questions' => (int) (clone $finished)->sum('total'),
                'percent' => ($total = (int) (clone $finished)->sum('total')) > 0 ? (int) round(100 * (int) (clone $finished)->sum('score') / $total) : null,
                'notes' => DB::table('study_notes')->where('user_id', $userId)->count(),
                'subjects' => $bySubject,
            ],
            'notes' => DB::table('study_notes')->where('user_id', $userId)->latest('id')->limit(20)->get(['id', 'subject', 'title', 'created_at']),
            'quizzes' => (clone $quizzes)->latest('id')->limit(20)->get(['id', 'subject', 'topic', 'difficulty', 'score', 'total', 'finished_at', 'created_at']),
        ]]);
    }

    /** Writes a new practice exam: on a topic, on one of the student's summaries, or on their past mistakes. */
    public function createQuiz(Request $request, StudyCoach $coach): JsonResponse
    {
        $data = $request->validate([
            'subject' => ['required', Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'grade' => ['nullable', Rule::in(array_keys(StudyCoach::GRADES))],
            'topic' => ['required_without_all:note_id,mistakes', 'nullable', 'string', 'max:300'],
            'note_id' => ['nullable', 'integer'],
            'mistakes' => ['sometimes', 'boolean'],
            'difficulty' => ['sometimes', Rule::in(array_keys(StudyCoach::DIFFICULTIES))],
            'count' => ['sometimes', 'integer', Rule::in(StudyCoach::COUNTS)],
        ]);
        $user = $request->user();
        $note = isset($data['note_id']) ? DB::table('study_notes')->where('user_id', $user->id)->find($data['note_id']) : null;
        if (isset($data['note_id']) && $note === null) {
            abort(404);
        }
        $mistakes = ($data['mistakes'] ?? false) ? $coach->recentMistakes($user->id, $data['subject']) : [];
        if (($data['mistakes'] ?? false) && $mistakes === []) {
            return $this->error('no_mistakes');
        }
        $ask = [
            'subject' => $data['subject'], 'grade' => $data['grade'] ?? null,
            'topic' => trim((string) ($data['topic'] ?? '')) ?: ($note?->title ?? 'مراجعة أخطائي في '.StudyCoach::SUBJECTS[$data['subject']]),
            'difficulty' => $data['difficulty'] ?? 'medium', 'count' => (int) ($data['count'] ?? 10),
            'source' => $note === null ? null : $this->noteSource($note), 'mistakes' => $mistakes,
        ];

        return $this->paid($request, 'study_quiz', function (bool $paid) use ($coach, $ask, $user, $note) {
            $quiz = $coach->writeQuiz($ask, $paid);
            $id = DB::table('study_quizzes')->insertGetId([
                'user_id' => $user->id, 'note_id' => $note?->id, 'subject' => $ask['subject'], 'grade' => $ask['grade'],
                'topic' => $quiz['title'], 'difficulty' => $ask['difficulty'], 'questions' => json_encode($quiz['questions'], JSON_UNESCAPED_UNICODE),
                'total' => count($quiz['questions']), 'created_at' => now(), 'updated_at' => now(),
            ]);

            return $this->quizPayload(DB::table('study_quizzes')->find($id));
        });
    }

    public function showQuiz(Request $request, int $id): JsonResponse
    {
        return response()->json(['data' => $this->quizPayload($this->ownedQuiz($request, $id))]);
    }

    /** Marks the exam: the right answers and explanations come back only now. */
    public function submitQuiz(Request $request, int $id): JsonResponse
    {
        $quiz = $this->ownedQuiz($request, $id);
        $data = $request->validate([
            'answers' => ['required', 'array', 'size:'.$quiz->total],
            'answers.*' => ['nullable', 'integer', 'min:0', 'max:4'],
            'seconds' => ['sometimes', 'integer', 'min:0', 'max:86400'],
        ]);
        if ($quiz->finished_at === null) {
            $questions = json_decode($quiz->questions, true);
            $answers = array_map(fn ($a) => $a === null ? null : (int) $a, array_values($data['answers']));
            $score = count(array_filter($questions, fn ($q, $i) => ($answers[$i] ?? null) === $q['answer'], ARRAY_FILTER_USE_BOTH));
            DB::table('study_quizzes')->where('id', $quiz->id)->whereNull('finished_at')->update([
                'answers' => json_encode($answers), 'score' => $score, 'seconds' => $data['seconds'] ?? null,
                'finished_at' => now(), 'updated_at' => now(),
            ]);
            $quiz = DB::table('study_quizzes')->find($quiz->id);
        }

        return response()->json(['data' => $this->quizPayload($quiz)]);
    }

    /** «لخّصلي الملزمة»: photos of pages, a PDF/Word file, or pasted text. */
    public function createNote(Request $request, StudyCoach $coach): JsonResponse
    {
        $data = $request->validate([
            'subject' => ['required', Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'grade' => ['nullable', Rule::in(array_keys(StudyCoach::GRADES))],
            'text' => ['nullable', 'string', 'max:30000'],
            'photos' => ['sometimes', 'array', 'max:'.StudyCoach::MAX_PHOTOS],
            'photos.*' => ['file', 'max:6144'],
            'document' => ['sometimes', 'file', 'max:10240'],
        ]);
        $photos = [];
        foreach ($request->file('photos', []) as $file) {
            $bytes = (string) file_get_contents($file->getRealPath());
            $mime = (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
            if (! in_array($mime, self::IMAGE_TYPES, true) || @getimagesizefromstring($bytes) === false) {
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
                return response()->json(['code' => 'document_invalid', 'message' => 'ما قدرناش نقرا الملف. لو هو صور ممسوحة، صوّر الصفحات وابعتها كصور.'], 422);
            }
            $text = trim($text."\n\n".$read['text']);
        }
        if ($photos === [] && mb_strlen(trim($text)) < 40) {
            return $this->error('nothing_to_summarize');
        }
        $user = $request->user();

        return $this->paid($request, 'study_summary', function (bool $paid) use ($coach, $data, $photos, $text, $user) {
            $made = $coach->summarize($data['subject'], $data['grade'] ?? null, $photos, $text, $paid);
            $id = DB::table('study_notes')->insertGetId([
                'user_id' => $user->id, 'subject' => $data['subject'], 'grade' => $data['grade'] ?? null, 'title' => $made['title'],
                'source_text' => $made['source'], 'summary' => json_encode($made['summary'], JSON_UNESCAPED_UNICODE),
                'created_at' => now(), 'updated_at' => now(),
            ]);

            return $this->notePayload(DB::table('study_notes')->find($id));
        });
    }

    public function showNote(Request $request, int $id): JsonResponse
    {
        $note = DB::table('study_notes')->where('user_id', $request->user()->id)->find($id) ?? abort(404);

        return response()->json(['data' => $this->notePayload($note)]);
    }

    public function deleteNote(Request $request, int $id): JsonResponse
    {
        DB::table('study_notes')->where('user_id', $request->user()->id)->where('id', $id)->delete();

        return response()->json(['data' => ['deleted' => true]]);
    }

    /** Charges one message, runs the work, and gives the message back if it fails. */
    private function paid(Request $request, string $reason, callable $work): JsonResponse
    {
        $coach = app(StudyCoach::class);
        try {
            $charge = $coach->charge($request->user(), $reason);
        } catch (AiAdmissionDenied $denied) {
            return response()->json(['code' => $denied->reason, 'upgrade' => in_array($denied->reason, ['account_daily_limit', 'plan_required'], true),
                'message' => 'خلصت رسائلك لليوم. اشترك ولا اعزم صاحبك باش تكمّل المذاكرة.'], $denied->status);
        }
        try {
            return response()->json(['data' => $work($charge['paid'])], 201);
        } catch (Throwable $e) {
            $coach->refund($request->user(), $charge, $reason.'_failed');
            $known = $e instanceof RuntimeException && isset(self::ERRORS[$e->getMessage()]);
            if (! $known) {
                report($e);
            }

            return $this->error($known ? $e->getMessage() : ($reason === 'study_quiz' ? 'quiz_unreadable' : 'summary_unreadable'));
        }
    }

    private function error(string $code): JsonResponse
    {
        [$message, $status] = self::ERRORS[$code];

        return response()->json(['code' => $code, 'message' => $message], $status);
    }

    private function ownedQuiz(Request $request, int $id): object
    {
        return DB::table('study_quizzes')->where('user_id', $request->user()->id)->find($id) ?? abort(404);
    }

    private function noteSource(object $note): string
    {
        $summary = json_decode($note->summary, true) ?: [];

        return trim(($summary['summary'] ?? '')."\n".implode("\n", $summary['points'] ?? [])."\n\n".$note->source_text);
    }

    /** @return array<string, mixed> right answers only once the exam is finished */
    private function quizPayload(object $quiz): array
    {
        $finished = $quiz->finished_at !== null;
        $answers = $finished ? (json_decode((string) $quiz->answers, true) ?: []) : [];

        return [
            'id' => $quiz->id, 'subject' => $quiz->subject, 'grade' => $quiz->grade, 'topic' => $quiz->topic, 'difficulty' => $quiz->difficulty,
            'note_id' => $quiz->note_id, 'total' => (int) $quiz->total, 'score' => $quiz->score === null ? null : (int) $quiz->score,
            'seconds' => $quiz->seconds === null ? null : (int) $quiz->seconds, 'finished' => $finished, 'created_at' => $quiz->created_at,
            'questions' => array_map(fn ($q, $i) => ['q' => $q['q'], 'choices' => $q['choices']] + ($finished
                ? ['answer' => $q['answer'], 'explain' => $q['explain'], 'chosen' => $answers[$i] ?? null] : []),
                json_decode($quiz->questions, true), array_keys(json_decode($quiz->questions, true))),
        ];
    }

    /** @return array<string, mixed> */
    private function notePayload(object $note): array
    {
        return ['id' => $note->id, 'subject' => $note->subject, 'grade' => $note->grade, 'title' => $note->title,
            'created_at' => $note->created_at] + (json_decode($note->summary, true) ?: []);
    }
}
