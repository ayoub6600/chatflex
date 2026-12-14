<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Ai\Files\DocumentReader;
use App\Domains\Study\LectureTranscriber;
use App\Domains\Study\StudyBank;
use App\Domains\Study\StudyCoach;
use App\Domains\Study\StudyTools;
use App\Http\Controllers\Controller;
use Carbon\CarbonImmutable;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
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
        'paper_unreadable' => ['ما قدرناش نقرا الورقة. صوّرها قريب وفي ضو باهي.', 422],
        'marking_unreadable' => ['ما قدرناش نصحح المرة هذي. جرّب مرة ثانية.', 503],
        'plan_dates' => ['تاريخ الامتحان لازم يكون بعد اليوم وفي خلال 120 يوم.', 422],
        'plan_failed' => ['ما قدرناش نجهز الخطة توا. جرّب بعد شوية.', 503],
        'lecture_unavailable' => ['تلخيص المحاضرات الصوتية مش متاح توا. ابعت ملزمة الدكتور كصور ولا PDF.', 503],
        'lecture_unreadable' => ['ما قدرناش نسمع المحاضرة. سجّل قريب من الدكتور وجرّب مرة ثانية.', 422],
        'lecture_too_long' => ['المحاضرة أطول من المسموح للحساب المجاني. اشترك باش تلخّص المحاضرات الطويلة، ولا قصّها.', 402],
        'lecture_daily_limit' => ['وصلت حد المحاضرات لليوم. كمّل بكرة.', 429],
        'bank_unreadable' => ['ما قدرناش نقرا أسئلة الورقة. صوّرها بوضوح ولا الصق النص.', 422],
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
            'cards_due' => DB::table('study_cards')->where('user_id', $userId)->where('due_at', '<=', now())->count(),
            'cards' => DB::table('study_cards')->where('user_id', $userId)->count(),
            'predicted' => $this->predicted($userId),
            'plan' => ($plan = DB::table('study_plans')->where('user_id', $userId)->first()) === null ? null
                : ['exam_date' => $plan->exam_date, 'days_left' => max(0, (int) CarbonImmutable::now('Africa/Tripoli')->startOfDay()->diffInDays(CarbonImmutable::parse($plan->exam_date), false)),
                    'today' => StudyTools::today($plan)],
            'papers' => DB::table('study_reviews')->where('user_id', $userId)->latest('id')->limit(10)->get(['id', 'subject', 'result', 'created_at'])
                ->map(fn ($r) => ['id' => $r->id, 'subject' => $r->subject, 'score' => json_decode($r->result, true)['score'] ?? null, 'created_at' => $r->created_at]),
            'notes' => DB::table('study_notes')->where('user_id', $userId)->latest('id')->limit(20)->get(['id', 'subject', 'title', 'kind', 'created_at']),
            'is_owner' => (bool) $request->user()->is_admin,
            'bank_papers' => DB::table('study_bank_papers')->where('status', 'published')->count(),
            'tutor_status' => DB::table('study_tutors')->where('user_id', $userId)->value('status'),
            'lectures' => app(LectureTranscriber::class)->available($request->user()),
            'quizzes' => (clone $quizzes)->latest('id')->limit(20)->get(['id', 'subject', 'topic', 'difficulty', 'mode', 'score', 'total', 'finished_at', 'created_at']),
        ]]);
    }

    /** Writes a new practice exam: on a topic, on one of the student's summaries, or on their past mistakes. */
    public function createQuiz(Request $request, StudyCoach $coach): JsonResponse
    {
        $data = $request->validate([
            'subject' => ['required', Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'grade' => ['nullable', Rule::in(array_keys(StudyCoach::GRADES))],
            'topic' => [Rule::requiredIf(fn () => ! $request->filled('note_id') && ! $request->filled('bank_paper_id') && ! $request->boolean('mistakes') && $request->input('mode') !== 'exam'), 'nullable', 'string', 'max:300'],
            'note_id' => ['nullable', 'integer'],
            'mistakes' => ['sometimes', 'boolean'],
            'difficulty' => ['sometimes', Rule::in(array_keys(StudyCoach::DIFFICULTIES))],
            'count' => ['sometimes', 'integer', Rule::in(StudyCoach::COUNTS)],
            'mode' => ['sometimes', Rule::in(['practice', 'exam'])],
            'bank_paper_id' => ['nullable', 'integer'],
        ]);
        $user = $request->user();
        $simulator = ($data['mode'] ?? 'practice') === 'exam';
        $note = isset($data['note_id']) ? DB::table('study_notes')->where('user_id', $user->id)->find($data['note_id']) : null;
        if (isset($data['note_id']) && $note === null) {
            abort(404);
        }
        $bank = isset($data['bank_paper_id']) ? DB::table('study_bank_papers')->where('status', 'published')->find($data['bank_paper_id']) : null;
        if (isset($data['bank_paper_id']) && $bank === null) {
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

        if ($bank !== null) {
            // «امتحان على نمطه»: new questions in the style of a real past paper (never the paper's own answers).
            $ask['difficulty'] = 'exam';
            $ask['topic'] = 'على نمط '.$bank->title;
            $ask['source'] = StudyBank::asSource($bank)."\n\nاكتب أسئلة جديدة بنفس أفكار ومستوى وصياغة الورقة هذي، مش نفس الأسئلة.";
        }
        if ($simulator) {
            $ask['difficulty'] = 'exam';
            $ask['topic'] = trim((string) ($data['topic'] ?? '')) ?: ($note?->title ?? 'المنهج كامل');
        }

        return $this->paid($request, 'study_quiz', function (bool $paid) use ($coach, $ask, $user, $note, $simulator, $bank) {
            $quiz = $simulator ? app(StudyTools::class)->writeExam($ask, $paid) : $coach->writeQuiz($ask, $paid);
            $id = DB::table('study_quizzes')->insertGetId([
                'user_id' => $user->id, 'note_id' => $note?->id, 'bank_paper_id' => $bank?->id, 'subject' => $ask['subject'], 'grade' => $ask['grade'],
                'mode' => $simulator ? 'exam' : 'practice', 'time_limit' => $simulator ? StudyTools::EXAM_SECONDS : null,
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

            app(StudyTools::class)->addCards($user->id, $id, $data['subject'], $made['summary']['cards']);

            return $this->notePayload(DB::table('study_notes')->find($id));
        });
    }

    /**
     * «لخّصلي المحاضرة»: a recorded lecture becomes a summary with cards, like a ملزمة.
     * One message for each started block of minutes; free accounts only short lectures.
     */
    public function createLecture(Request $request, StudyCoach $coach, LectureTranscriber $transcriber): JsonResponse
    {
        $data = $request->validate([
            'subject' => ['required', Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'seconds' => ['required', 'integer', 'min:10', 'max:10800'],
            'audio' => ['required', 'file', 'max:'.intdiv(LectureTranscriber::MAX_BYTES, 1024)],
        ]);
        $user = $request->user();
        if (! $transcriber->available($user)) {
            return $this->error('lecture_unavailable');
        }
        $bytes = (string) file_get_contents($request->file('audio')->getRealPath());
        $mime = (string) (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
        if (! str_starts_with($mime, 'audio/') && ! in_array($mime, ['video/mp4', 'video/3gpp', 'application/ogg', 'video/webm'], true)) {
            return response()->json(['code' => 'audio_invalid', 'message' => 'الملف لازم يكون تسجيل صوتي (m4a ولا mp3 ولا wav).'], 422);
        }
        $day = 'study-lectures:'.$user->id.':'.now('Africa/Tripoli')->toDateString();
        Cache::add($day, 0, now()->addDays(2));
        if (! $user->is_admin && (int) Cache::get($day) >= (int) config('chatflex.study.lectures_per_day')) {
            return $this->error('lecture_daily_limit');
        }
        $minutes = (int) ceil($data['seconds'] / 60);
        $units = max(1, (int) ceil($minutes / max(1, (int) config('chatflex.study.lecture_block_minutes'))));
        $balance = (int) DB::table('subscriptions')->where('user_id', $user->id)->where('ends_at', '>', now())->sum('units_remaining');
        if (! $user->is_admin && $balance < $units && $minutes > (int) config('chatflex.study.free_lecture_minutes')) {
            return $this->error('lecture_too_long');
        }
        try {
            $charge = $coach->charge($user, 'study_lecture', $units);
        } catch (AiAdmissionDenied $denied) {
            return response()->json(['code' => $denied->reason, 'upgrade' => true, 'message' => 'خلصت رسائلك لليوم. اشترك ولا اعزم صاحبك باش تكمّل المذاكرة.'], $denied->status);
        }
        if (! $charge['paid'] && $minutes > (int) config('chatflex.study.free_lecture_minutes')) {
            $coach->refund($user, $charge, 'study_lecture_failed');

            return $this->error('lecture_too_long');
        }
        Cache::increment($day);
        try {
            $heard = $transcriber->transcribe($user, $bytes, $mime, 'lecture.'.($request->file('audio')->getClientOriginalExtension() ?: 'm4a'));
            $made = $coach->summarize($data['subject'], 'uni', [], "تفريغ محاضرة جامعية مسجّلة:\n".$heard['text'], $charge['paid']);
            $id = DB::table('study_notes')->insertGetId([
                'user_id' => $user->id, 'subject' => $data['subject'], 'grade' => 'uni', 'title' => $made['title'], 'kind' => 'lecture',
                'audio_seconds' => $heard['seconds'] ?? $data['seconds'],
                'source_text' => $made['source'], 'summary' => json_encode($made['summary'], JSON_UNESCAPED_UNICODE),
                'created_at' => now(), 'updated_at' => now(),
            ]);
            app(StudyTools::class)->addCards($user->id, $id, $data['subject'], $made['summary']['cards']);

            return response()->json(['data' => $this->notePayload(DB::table('study_notes')->find($id))], 201);
        } catch (Throwable $e) {
            $coach->refund($user, $charge, 'study_lecture_failed');
            Cache::decrement($day);
            $known = $e instanceof RuntimeException && isset(self::ERRORS[$e->getMessage()]);
            if (! $known) {
                report($e);
            }

            return $this->error($known ? $e->getMessage() : 'summary_unreadable');
        }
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

    /** «صحّحلي ورقتي»: photos of the question and the student's own written answer. */
    public function markPaper(Request $request, StudyTools $tools): JsonResponse
    {
        $data = $request->validate([
            'subject' => ['required', Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'grade' => ['nullable', Rule::in(array_keys(StudyCoach::GRADES))],
            'question' => ['nullable', 'string', 'max:2000'],
            'photos' => ['required', 'array', 'min:1', 'max:3'],
            'photos.*' => ['file', 'max:6144'],
        ]);
        $photos = $this->photos($request);
        if ($photos === null) {
            return response()->json(['code' => 'image_invalid', 'message' => 'الصور لازم تكون JPEG ولا PNG ولا WebP.'], 422);
        }
        $user = $request->user();

        return $this->paid($request, 'study_marking', function (bool $paid) use ($tools, $data, $photos, $user) {
            $marked = $tools->markPaper($data['subject'], $data['grade'] ?? null, $photos, trim((string) ($data['question'] ?? '')), $paid);
            $id = DB::table('study_reviews')->insertGetId(['user_id' => $user->id, 'subject' => $data['subject'], 'read_text' => $marked['read'],
                'result' => json_encode($marked['result'], JSON_UNESCAPED_UNICODE), 'created_at' => now(), 'updated_at' => now()]);

            return $this->paperPayload(DB::table('study_reviews')->find($id));
        });
    }

    public function showPaper(Request $request, int $id): JsonResponse
    {
        return response()->json(['data' => $this->paperPayload(DB::table('study_reviews')->where('user_id', $request->user()->id)->find($id) ?? abort(404))]);
    }

    /** Cards due now (oldest first), for «الحفظ الذكي». */
    public function dueCards(Request $request): JsonResponse
    {
        $cards = DB::table('study_cards')->where('user_id', $request->user()->id)->where('due_at', '<=', now())
            ->orderBy('due_at')->limit(30)->get(['id', 'subject', 'question', 'answer', 'box']);

        return response()->json(['data' => $cards, 'meta' => ['total' => DB::table('study_cards')->where('user_id', $request->user()->id)->count()]]);
    }

    public function reviewCard(Request $request, StudyTools $tools, int $id): JsonResponse
    {
        $data = $request->validate(['knew' => ['required', 'boolean']]);
        $card = DB::table('study_cards')->where('user_id', $request->user()->id)->find($id) ?? abort(404);

        return response()->json(['data' => $tools->review($card, (bool) $data['knew'])]);
    }

    public function showPlan(Request $request): JsonResponse
    {
        $plan = DB::table('study_plans')->where('user_id', $request->user()->id)->first();

        return response()->json(['data' => $plan === null ? null : $this->planPayload($plan)]);
    }

    /** «خطة المذاكرة»: the exam date and subjects become a day-by-day plan with a daily reminder. */
    public function createPlan(Request $request, StudyTools $tools): JsonResponse
    {
        $data = $request->validate([
            'exam_date' => ['required', 'date_format:Y-m-d'],
            'subjects' => ['required', 'array', 'min:1', 'max:8'],
            'subjects.*' => ['distinct', Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'grade' => ['nullable', Rule::in(array_keys(StudyCoach::GRADES))],
            'per_day' => ['sometimes', 'integer', 'min:1', 'max:6'],
            'remind_hour' => ['sometimes', 'integer', 'min:0', 'max:23'],
        ]);
        $exam = CarbonImmutable::parse($data['exam_date'], 'Africa/Tripoli');
        $days = (int) CarbonImmutable::now('Africa/Tripoli')->startOfDay()->diffInDays($exam, false);
        if ($days < 1 || $days > StudyTools::MAX_PLAN_DAYS) {
            return $this->error('plan_dates');
        }
        $user = $request->user();

        return $this->paid($request, 'study_plan', function (bool $paid) use ($tools, $data, $exam, $user) {
            $days = $tools->plan(array_values($data['subjects']), $data['grade'] ?? null, $exam, (int) ($data['per_day'] ?? 2), $paid);
            DB::table('study_plans')->updateOrInsert(['user_id' => $user->id], [
                'exam_date' => $exam->toDateString(), 'subjects' => json_encode(array_values($data['subjects'])), 'days' => json_encode($days, JSON_UNESCAPED_UNICODE),
                'remind_hour' => $data['remind_hour'] ?? 18, 'reminded_on' => null, 'created_at' => now(), 'updated_at' => now(),
            ]);

            return $this->planPayload(DB::table('study_plans')->where('user_id', $user->id)->first());
        });
    }

    /** Ticks a day done (or not). */
    public function markPlanDay(Request $request, int $index): JsonResponse
    {
        $data = $request->validate(['done' => ['required', 'boolean']]);
        $plan = DB::table('study_plans')->where('user_id', $request->user()->id)->first() ?? abort(404);
        $days = json_decode($plan->days, true) ?: [];
        abort_unless(isset($days[$index]), 404);
        $days[$index]['done'] = (bool) $data['done'];
        DB::table('study_plans')->where('id', $plan->id)->update(['days' => json_encode($days, JSON_UNESCAPED_UNICODE), 'updated_at' => now()]);

        return response()->json(['data' => $this->planPayload(DB::table('study_plans')->find($plan->id))]);
    }

    public function deletePlan(Request $request): JsonResponse
    {
        DB::table('study_plans')->where('user_id', $request->user()->id)->delete();

        return response()->json(['data' => ['deleted' => true]]);
    }

    /** @return array<string, mixed> */
    private function planPayload(object $plan): array
    {
        return ['exam_date' => $plan->exam_date, 'subjects' => json_decode($plan->subjects, true), 'remind_hour' => (int) $plan->remind_hour,
            'days' => json_decode($plan->days, true), 'today' => StudyTools::today($plan)];
    }

    /** @return array<string, mixed> */
    private function paperPayload(object $paper): array
    {
        return ['id' => $paper->id, 'subject' => $paper->subject, 'read' => $paper->read_text, 'created_at' => $paper->created_at] + (json_decode($paper->result, true) ?: []);
    }

    /** The mark the student is heading for: the average of their last three certificate simulations per subject. */
    private function predicted(int $userId): array
    {
        $out = [];
        $rows = DB::table('study_quizzes')->where('user_id', $userId)->where('mode', 'exam')->whereNotNull('finished_at')->where('total', '>', 0)
            ->latest('id')->limit(60)->get(['subject', 'score', 'total']);
        foreach ($rows->groupBy('subject') as $subject => $exams) {
            $marks = $exams->take(3)->map(fn ($e) => 100 * $e->score / $e->total);
            $mark = (int) round($marks->avg());
            $out[] = ['subject' => $subject, 'mark' => $mark, 'label' => StudyTools::gradeLabel($mark), 'exams' => $exams->count()];
        }

        return $out;
    }

    /** @return array<int, array{mime: string, bytes: string}>|null null when a file is not a photo */
    private function photos(Request $request): ?array
    {
        $photos = [];
        foreach ($request->file('photos', []) as $file) {
            $bytes = (string) file_get_contents($file->getRealPath());
            $mime = (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
            if (! in_array($mime, self::IMAGE_TYPES, true) || @getimagesizefromstring($bytes) === false) {
                return null;
            }
            $photos[] = ['mime' => $mime, 'bytes' => $bytes];
        }

        return $photos;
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

            return $this->error($known ? $e->getMessage() : match ($reason) {
                'study_quiz' => 'quiz_unreadable', 'study_marking' => 'marking_unreadable', 'study_plan' => 'plan_failed', default => 'summary_unreadable',
            });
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
            'mode' => $quiz->mode ?? 'practice', 'challenge_id' => $quiz->challenge_id ?? null, 'time_limit' => isset($quiz->time_limit) ? (int) $quiz->time_limit : null,
            'out_of_100' => $finished && $quiz->total > 0 ? (int) round(100 * $quiz->score / $quiz->total) : null,
            'grade_label' => $finished && $quiz->total > 0 ? StudyTools::gradeLabel((int) round(100 * $quiz->score / $quiz->total)) : null,
            'questions' => array_map(fn ($q, $i) => ['q' => $q['q'], 'choices' => $q['choices']] + ($finished
                ? ['answer' => $q['answer'], 'explain' => $q['explain'], 'chosen' => $answers[$i] ?? null] : []),
                json_decode($quiz->questions, true), array_keys(json_decode($quiz->questions, true))),
        ];
    }

    /** @return array<string, mixed> */
    private function notePayload(object $note): array
    {
        return ['id' => $note->id, 'subject' => $note->subject, 'grade' => $note->grade, 'title' => $note->title,
            'kind' => $note->kind ?? 'notes', 'audio_seconds' => $note->audio_seconds ?? null, 'created_at' => $note->created_at] + (json_decode($note->summary, true) ?: []);
    }
}
