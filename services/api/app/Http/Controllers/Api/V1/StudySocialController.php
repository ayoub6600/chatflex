<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Safety\ContentSafety;
use App\Domains\Study\StudyCoach;
use App\Domains\Study\StudyReport;
use App\Http\Controllers\Controller;
use Illuminate\Database\QueryException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

/**
 * Study mode with other people: challenges between friends, the honour board by city
 * and school (nicknames only), and the parent's view a student chooses to share.
 */
final class StudySocialController extends Controller
{
    public const CITIES = ['طرابلس', 'بنغازي', 'مصراتة', 'الزاوية', 'البيضاء', 'سبها', 'زليتن', 'الخمس', 'طبرق', 'درنة', 'سرت', 'غريان',
        'صبراتة', 'أجدابيا', 'ترهونة', 'المرج', 'الزنتان', 'يفرن', 'نالوت', 'الكفرة', 'أوباري', 'غات', 'بني وليد', 'جنزور', 'تاجوراء',
        'صرمان', 'العجيلات', 'زوارة', 'مسلاتة', 'القره بوللي', 'هون', 'ودان', 'مرزق', 'براك', 'شحات', 'القبة', 'توكرة', 'أخرى'];

    /** Codes without letters people confuse (0/O, 1/I). */
    private const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

    public function profile(Request $request): JsonResponse
    {
        $profile = DB::table('study_profiles')->where('user_id', $request->user()->id)->first();

        return response()->json(['data' => $profile === null ? null : $this->profilePayload($profile), 'meta' => ['cities' => self::CITIES]]);
    }

    public function saveProfile(Request $request): JsonResponse
    {
        $data = $request->validate([
            'nickname' => ['required', 'string', 'min:2', 'max:24', 'regex:/^[\p{L}\p{N} _.\-]+$/u'],
            'city' => ['nullable', Rule::in(self::CITIES)],
            'school' => ['nullable', 'string', 'max:80'],
        ]);
        $school = trim((string) ($data['school'] ?? '')) ?: null;
        // Nicknames are seen by other students (App Store 1.2): nothing sexual, hateful or violent.
        $safety = app(ContentSafety::class);
        foreach (['nickname' => $data['nickname'], 'school' => (string) $school] as $field => $value) {
            if ($value !== '' && ($blocked = ContentSafety::local($value, 'image') ?? $safety->text($value, 'image')) !== null) {
                $safety->record((int) $request->user()->id, 'nickname', $blocked, $value);
                throw ValidationException::withMessages([$field => 'الاسم هذا ما ينفعش يظهر للطلاب، اختار اسم ثاني.']);
            }
        }
        DB::table('study_profiles')->updateOrInsert(['user_id' => $request->user()->id], [
            'nickname' => trim($data['nickname']), 'city' => $data['city'] ?? null, 'school' => $school,
            'school_key' => $school === null ? null : mb_strtolower((string) preg_replace('/\s+|ال/u', '', $school)),
            'created_at' => now(), 'updated_at' => now(),
        ]);

        return $this->profile($request);
    }

    /** «لوحة الشرف»: points this week (right answers in finished exams), for everyone, a city or a school. */
    public function leaderboard(Request $request): JsonResponse
    {
        $data = $request->validate(['scope' => ['sometimes', Rule::in(['all', 'city', 'school'])]]);
        $scope = $data['scope'] ?? 'all';
        $mine = DB::table('study_profiles')->where('user_id', $request->user()->id)->first();
        // Students this customer blocked never show on their board.
        $blocked = SafetyController::blockedBy((int) $request->user()->id);
        $board = DB::table('study_quizzes as q')->join('study_profiles as p', 'p.user_id', '=', 'q.user_id')
            ->whereNotNull('q.finished_at')->where('q.finished_at', '>=', StudyReport::weekStart())
            ->when($blocked !== [], fn ($q) => $q->whereNotIn('q.user_id', $blocked))
            ->when($scope === 'city', fn ($q) => $q->where('p.city', $mine?->city ?? '—'))
            ->when($scope === 'school', fn ($q) => $q->where('p.school_key', $mine?->school_key ?? '—'))
            ->groupBy('q.user_id', 'p.nickname', 'p.city')
            ->selectRaw('q.user_id, p.nickname, p.city, sum(q.score) as points, count(*) as quizzes')
            ->orderByDesc('points')->orderBy('q.user_id')->get();
        $rank = $board->search(fn ($row) => (int) $row->user_id === $request->user()->id);

        return response()->json(['data' => [
            'scope' => $scope, 'week_start' => StudyReport::weekStart()->toIso8601String(),
            'top' => $board->take(20)->values()->map(fn ($row, $i) => ['rank' => $i + 1, 'nickname' => $row->nickname, 'city' => $row->city,
                'points' => (int) $row->points, 'quizzes' => (int) $row->quizzes, 'me' => (int) $row->user_id === $request->user()->id,
                'player' => (int) $row->user_id === $request->user()->id ? null : SafetyController::playerToken((int) $row->user_id)]),
            'me' => $rank === false ? null : ['rank' => $rank + 1, 'points' => (int) $board[$rank]->points],
            'profile' => $mine === null ? null : $this->profilePayload($mine),
        ]]);
    }

    /** «تحدّى صاحبك»: anyone with the code gets the same questions, free. */
    public function createChallenge(Request $request): JsonResponse
    {
        $data = $request->validate(['quiz_id' => ['required', 'integer']]);
        $user = $request->user();
        $quiz = DB::table('study_quizzes')->where('user_id', $user->id)->find($data['quiz_id']) ?? abort(404);
        if ($quiz->challenge_id !== null) {
            return response()->json(['data' => $this->challengePayload(DB::table('study_challenges')->find($quiz->challenge_id), $user->id)]);
        }
        for ($try = 0; ; $try++) {
            try {
                $id = DB::table('study_challenges')->insertGetId(['code' => $this->code(6), 'user_id' => $user->id, 'subject' => $quiz->subject,
                    'topic' => $quiz->topic, 'questions' => $quiz->questions, 'expires_at' => now()->addDays(7), 'created_at' => now(), 'updated_at' => now()]);
                break;
            } catch (QueryException $e) {
                if ($try >= 4) {
                    throw $e;
                }
            }
        }
        DB::table('study_quizzes')->where('id', $quiz->id)->update(['challenge_id' => $id]);

        return response()->json(['data' => $this->challengePayload(DB::table('study_challenges')->find($id), $user->id)], 201);
    }

    public function showChallenge(Request $request, string $code): JsonResponse
    {
        return response()->json(['data' => $this->challengePayload($this->challenge($code), $request->user()->id)]);
    }

    /** Joins with a code: the same questions as a new exam of their own (answers stay on the server). */
    public function joinChallenge(Request $request, string $code): JsonResponse
    {
        $challenge = $this->challenge($code);
        if ($challenge->expires_at < now()) {
            return response()->json(['code' => 'challenge_expired', 'message' => 'التحدي هذا خلص وقته. اطلب من صاحبك تحدي جديد.'], 410);
        }
        $user = $request->user();
        $quizId = DB::table('study_quizzes')->where('user_id', $user->id)->where('challenge_id', $challenge->id)->value('id')
            ?? DB::table('study_quizzes')->insertGetId([
                'user_id' => $user->id, 'subject' => $challenge->subject, 'topic' => $challenge->topic, 'difficulty' => 'medium', 'mode' => 'practice',
                'questions' => $challenge->questions, 'total' => count(json_decode($challenge->questions, true) ?: []),
                'challenge_id' => $challenge->id, 'created_at' => now(), 'updated_at' => now(),
            ]);

        return response()->json(['data' => ['quiz_id' => $quizId, 'challenge' => $this->challengePayload($challenge, $user->id)]]);
    }

    /** The student lets a parent see their numbers: a code that works once, for a day. */
    public function parentCode(Request $request): JsonResponse
    {
        $userId = $request->user()->id;
        if (! DB::table('study_profiles')->where('user_id', $userId)->exists()) {
            DB::table('study_profiles')->insert(['user_id' => $userId, 'nickname' => 'طالب', 'created_at' => now(), 'updated_at' => now()]);
        }
        $code = $this->code(8);
        DB::table('study_profiles')->where('user_id', $userId)->update(['parent_code' => $code, 'parent_code_expires_at' => now()->addDay(), 'updated_at' => now()]);

        return response()->json(['data' => ['code' => $code, 'expires_at' => now()->addDay()->toIso8601String()]]);
    }

    /** Who can see the student's numbers, and taking that back. */
    public function guardians(Request $request): JsonResponse
    {
        return response()->json(['data' => DB::table('study_guardians as g')->join('users as u', 'u.id', '=', 'g.guardian_id')
            ->where('g.student_id', $request->user()->id)->get(['g.id', 'u.name', 'g.created_at'])]);
    }

    public function removeGuardian(Request $request, int $id): JsonResponse
    {
        DB::table('study_guardians')->where('student_id', $request->user()->id)->where('id', $id)->delete();

        return response()->json(['data' => ['removed' => true]]);
    }

    /** A parent adds a child with the code the child shared. */
    public function addChild(Request $request): JsonResponse
    {
        $data = $request->validate(['code' => ['required', 'string', 'max:12']]);
        $profile = DB::table('study_profiles')->where('parent_code', strtoupper(trim($data['code'])))->where('parent_code_expires_at', '>', now())->first();
        if ($profile === null || $profile->user_id === $request->user()->id) {
            return response()->json(['code' => 'parent_code_invalid', 'message' => 'الكود غلط ولا خلص وقته. خلي ولدك يعمل كود جديد من وضع الدراسة.'], 422);
        }
        DB::table('study_guardians')->insertOrIgnore(['guardian_id' => $request->user()->id, 'student_id' => $profile->user_id, 'created_at' => now(), 'updated_at' => now()]);
        DB::table('study_profiles')->where('id', $profile->id)->update(['parent_code' => null, 'parent_code_expires_at' => null]);

        return $this->children($request, app(StudyReport::class), 201);
    }

    /** The parent's dashboard: each child's week. */
    public function children(Request $request, StudyReport $report, int $status = 200): JsonResponse
    {
        $children = DB::table('study_guardians as g')->join('users as u', 'u.id', '=', 'g.student_id')
            ->leftJoin('study_profiles as p', 'p.user_id', '=', 'g.student_id')
            ->where('g.guardian_id', $request->user()->id)->get(['g.id', 'g.student_id', 'u.name', 'p.nickname']);

        return response()->json(['data' => $children->map(fn ($child) => ['id' => $child->id, 'name' => $child->name ?: $child->nickname,
            'week' => $report->week((int) $child->student_id)])->values()], $status);
    }

    public function removeChild(Request $request, int $id): JsonResponse
    {
        DB::table('study_guardians')->where('guardian_id', $request->user()->id)->where('id', $id)->delete();

        return response()->json(['data' => ['removed' => true]]);
    }

    private function challenge(string $code): object
    {
        return DB::table('study_challenges')->where('code', strtoupper($code))->first() ?? abort(404);
    }

    /** @return array<string, mixed> */
    private function challengePayload(object $challenge, int $userId): array
    {
        $players = DB::table('study_quizzes as q')->leftJoin('study_profiles as p', 'p.user_id', '=', 'q.user_id')
            ->where('q.challenge_id', $challenge->id)->orderByRaw('q.finished_at is null')->orderByDesc('q.score')->orderBy('q.seconds')
            ->limit(50)->get(['q.user_id', 'q.score', 'q.total', 'q.seconds', 'q.finished_at', 'p.nickname']);
        // Students this customer blocked are left out of the challenge they see.
        $blocked = SafetyController::blockedBy($userId);
        $players = $players->reject(fn ($p) => in_array((int) $p->user_id, $blocked, true));

        return [
            'code' => $challenge->code, 'subject' => $challenge->subject, 'subject_name' => StudyCoach::SUBJECTS[$challenge->subject] ?? '',
            'topic' => $challenge->topic, 'expires_at' => $challenge->expires_at, 'mine' => (int) $challenge->user_id === $userId,
            'share' => 'تحديتك في '.(StudyCoach::SUBJECTS[$challenge->subject] ?? 'امتحان').' على شات فلكس 🎓 خش لوضع الدراسة ← «عندي كود تحدي» واكتب: '.$challenge->code,
            'players' => $players->map(fn ($p) => ['nickname' => $p->nickname ?: 'طالب', 'score' => $p->finished_at === null ? null : (int) $p->score,
                'total' => (int) $p->total, 'seconds' => $p->seconds === null ? null : (int) $p->seconds, 'me' => (int) $p->user_id === $userId,
                'player' => (int) $p->user_id === $userId ? null : SafetyController::playerToken((int) $p->user_id)])->values(),
        ];
    }

    /** @return array<string, mixed> */
    private function profilePayload(object $profile): array
    {
        return ['nickname' => $profile->nickname, 'city' => $profile->city, 'school' => $profile->school];
    }

    private function code(int $length): string
    {
        $code = '';
        for ($i = 0; $i < $length; $i++) {
            $code .= self::CODE_ALPHABET[random_int(0, strlen(self::CODE_ALPHABET) - 1)];
        }

        return $code;
    }
}
