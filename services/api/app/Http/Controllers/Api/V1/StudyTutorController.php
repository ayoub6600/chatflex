<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Notifications\PushNotifier;
use App\Domains\Study\StudyCoach;
use App\Http\Controllers\Api\V1\StudySocialController as Social;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

/**
 * «مدرّسين ليبيين»: teachers apply, the owner approves them, students ask for a lesson. The
 * teacher's phone shows only after they accept. The student pays the teacher; ChatFlex's
 * commission is recorded on each finished lesson and the owner settles it with the teacher.
 */
final class StudyTutorController extends Controller
{
    private const OPEN = ['requested', 'accepted'];

    /** Approved teachers, best rated first. */
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate([
            'subject' => ['nullable', Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'grade' => ['nullable', Rule::in(array_keys(StudyCoach::GRADES))],
            'city' => ['nullable', Rule::in(Social::CITIES)],
        ]);
        $tutors = DB::table('study_tutors')->where('status', 'approved')
            ->when($data['city'] ?? null, fn ($q, $c) => $q->where(fn ($q) => $q->where('city', $c)->orWhere('online', true)))
            ->orderByRaw('case when rating_count = 0 then 0 else rating_sum * 1.0 / rating_count end desc')->orderByDesc('lessons')
            ->limit(200)->get()
            ->filter(fn ($t) => (! isset($data['subject']) || in_array($data['subject'], json_decode($t->subjects, true) ?: [], true))
                && (! isset($data['grade']) || in_array($data['grade'], json_decode($t->grades, true) ?: [], true)));

        return response()->json(['data' => [
            'cities' => Social::CITIES,
            'tutors' => $tutors->map(fn ($t) => $this->publicTutor($t))->values(),
        ]]);
    }

    /** The person's own teacher profile and the lesson requests sent to them. */
    public function mine(Request $request): JsonResponse
    {
        $tutor = DB::table('study_tutors')->where('user_id', $request->user()->id)->first();

        return response()->json(['data' => [
            'tutor' => $tutor === null ? null : $this->publicTutor($tutor) + ['phone' => $tutor->phone, 'status' => $tutor->status],
            'commission_percent' => (float) config('chatflex.study.tutor_commission_percent'),
            'bookings' => $tutor === null ? [] : DB::table('study_bookings')->where('tutor_id', $tutor->id)->latest('id')->limit(50)->get()
                ->map(fn ($b) => $this->booking($b, forTutor: true))->values(),
            'owed_lyd' => $tutor === null ? 0 : (float) DB::table('study_bookings')->where('tutor_id', $tutor->id)->where('commission_status', 'owed')->sum('commission_lyd'),
        ]]);
    }

    /** Apply as a teacher, or edit the profile. A changed profile waits for the owner again. */
    public function apply(Request $request): JsonResponse
    {
        $data = $request->validate([
            'name' => ['required', 'string', 'min:3', 'max:60'],
            'bio' => ['required', 'string', 'min:30', 'max:1200'],
            'subjects' => ['required', 'array', 'min:1', 'max:6'],
            'subjects.*' => [Rule::in(array_keys(StudyCoach::SUBJECTS))],
            'grades' => ['required', 'array', 'min:1'],
            'grades.*' => [Rule::in(array_keys(StudyCoach::GRADES))],
            'city' => ['required', Rule::in(Social::CITIES)],
            'price_lyd' => ['required', 'numeric', 'min:5', 'max:1000'],
            'online' => ['required', 'boolean'],
            'in_person' => ['required', 'boolean'],
            'phone' => ['required', 'string', 'regex:/^\+?[0-9]{9,15}$/'],
            'accept_terms' => ['accepted'],
        ]);
        $existing = DB::table('study_tutors')->where('user_id', $request->user()->id)->first();
        if ($existing?->status === 'suspended') {
            return response()->json(['code' => 'tutor_suspended', 'message' => 'حسابك كمدرّس موقوف. كلّم الدعم.'], 403);
        }
        $row = [
            'name' => trim($data['name']), 'bio' => trim($data['bio']),
            'subjects' => json_encode(array_values(array_unique($data['subjects']))), 'grades' => json_encode(array_values(array_unique($data['grades']))),
            'city' => $data['city'], 'price_lyd' => round((float) $data['price_lyd'], 2), 'online' => $data['online'], 'in_person' => $data['in_person'],
            'phone' => $data['phone'], 'status' => 'pending', 'updated_at' => now(),
        ];
        if ($existing === null) {
            DB::table('study_tutors')->insert($row + ['user_id' => $request->user()->id, 'created_at' => now()]);
        } else {
            DB::table('study_tutors')->where('id', $existing->id)->update($row);
        }

        return $this->mine($request);
    }

    /** A student asks a teacher for a lesson. */
    public function book(Request $request, int $id, PushNotifier $push): JsonResponse
    {
        $tutor = DB::table('study_tutors')->where('status', 'approved')->find($id) ?? abort(404);
        $data = $request->validate([
            'subject' => ['required', Rule::in(json_decode($tutor->subjects, true) ?: [])],
            'grade' => ['nullable', Rule::in(array_keys(StudyCoach::GRADES))],
            'message' => ['required', 'string', 'min:5', 'max:500'],
            'when_text' => ['nullable', 'string', 'max:80'],
            'minutes' => ['sometimes', 'integer', Rule::in([30, 60, 90, 120])],
        ]);
        $user = $request->user();
        if ($tutor->user_id === $user->id) {
            return response()->json(['code' => 'own_tutor', 'message' => 'ما تقدرش تحجز عند روحك.'], 422);
        }
        if (DB::table('study_bookings')->where('student_id', $user->id)->whereIn('status', self::OPEN)->count() >= 5) {
            return response()->json(['code' => 'too_many_bookings', 'message' => 'عندك 5 طلبات مفتوحة. استنى ردهم ولا ألغي واحد.'], 429);
        }
        $minutes = (int) ($data['minutes'] ?? 60);
        $price = round((float) $tutor->price_lyd * $minutes / 60, 2);
        $bookingId = DB::table('study_bookings')->insertGetId([
            'student_id' => $user->id, 'tutor_id' => $tutor->id, 'subject' => $data['subject'], 'grade' => $data['grade'] ?? null,
            'message' => trim($data['message']), 'when_text' => isset($data['when_text']) ? trim($data['when_text']) : null, 'minutes' => $minutes,
            'price_lyd' => $price, 'commission_lyd' => round($price * (float) config('chatflex.study.tutor_commission_percent') / 100, 2),
            'status' => 'requested', 'created_at' => now(), 'updated_at' => now(),
        ]);
        $push->notify((int) $tutor->user_id, [
            'ar' => ['طلب درس جديد 📚', 'طالب يبي درس في '.StudyCoach::SUBJECTS[$data['subject']].'. افتح وضع الدراسة ورد عليه.'],
            'en' => ['New lesson request 📚', 'A student wants a lesson. Open study mode to reply.'],
        ], ['screen' => 'study']);

        return response()->json(['data' => $this->booking(DB::table('study_bookings')->find($bookingId), forTutor: false)], 201);
    }

    /** The student's own lesson requests. The teacher's phone shows once they accept. */
    public function bookings(Request $request): JsonResponse
    {
        $rows = DB::table('study_bookings')->where('student_id', $request->user()->id)->latest('id')->limit(50)->get();

        return response()->json(['data' => $rows->map(fn ($b) => $this->booking($b, forTutor: false))->values()]);
    }

    /** Teacher: accept / decline / done. Student: cancel, or rate a finished lesson. */
    public function updateBooking(Request $request, int $id, PushNotifier $push): JsonResponse
    {
        $data = $request->validate([
            'action' => ['required', Rule::in(['accept', 'decline', 'done', 'cancel', 'rate'])],
            'rating' => ['required_if:action,rate', 'integer', 'min:1', 'max:5'],
            'review' => ['nullable', 'string', 'max:300'],
        ]);
        $user = $request->user();
        $booking = DB::table('study_bookings')->find($id) ?? abort(404);
        $tutor = DB::table('study_tutors')->find($booking->tutor_id);
        $isTutor = $tutor !== null && (int) $tutor->user_id === $user->id;
        $isStudent = (int) $booking->student_id === $user->id;
        abort_unless($isTutor || $isStudent, 404);

        $allowed = match ($data['action']) {
            'accept', 'decline' => $isTutor && $booking->status === 'requested',
            'done' => $isTutor && $booking->status === 'accepted',
            'cancel' => $isStudent && in_array($booking->status, self::OPEN, true),
            'rate' => $isStudent && $booking->status === 'done' && $booking->rating === null,
        };
        if (! $allowed) {
            return response()->json(['code' => 'booking_state', 'message' => 'ما ينفعش توا.'], 409);
        }
        DB::transaction(function () use ($data, $booking, $tutor) {
            $update = ['updated_at' => now()];
            switch ($data['action']) {
                case 'accept': $update['status'] = 'accepted';
                    break;
                case 'decline': $update['status'] = 'declined';
                    break;
                case 'cancel': $update['status'] = 'cancelled';
                    break;
                case 'done':
                    $update += ['status' => 'done', 'commission_status' => 'owed'];
                    DB::table('study_tutors')->where('id', $tutor->id)->increment('lessons');
                    break;
                case 'rate':
                    $update += ['rating' => $data['rating'], 'review' => isset($data['review']) ? trim($data['review']) : null];
                    DB::table('study_tutors')->where('id', $tutor->id)->update([
                        'rating_sum' => DB::raw('rating_sum + '.(int) $data['rating']), 'rating_count' => DB::raw('rating_count + 1'),
                    ]);
                    break;
            }
            DB::table('study_bookings')->where('id', $booking->id)->update($update);
        });
        if ($data['action'] === 'accept' || $data['action'] === 'decline') {
            $push->notify((int) $booking->student_id, $data['action'] === 'accept'
                ? ['ar' => ['المدرّس وافق ✅', $tutor->name.' وافق على الدرس. رقمه ظاهر عندك في وضع الدراسة.'], 'en' => ['Lesson accepted ✅', 'Your teacher accepted. Their number is in study mode.']]
                : ['ar' => ['المدرّس مش فاضي', $tutor->name.' ما يقدرش المرة هذي. جرّب مدرّس ثاني.'], 'en' => ['Teacher unavailable', 'Try another teacher.']],
                ['screen' => 'study']);
            if ($data['action'] === 'accept') {
                // Parents who follow this student know a lesson was booked.
                foreach (DB::table('study_guardians')->where('student_id', $booking->student_id)->pluck('guardian_id') as $guardian) {
                    $push->notify((int) $guardian, [
                        'ar' => ['درس خصوصي جديد', 'ولدك/بنتك حجز درس '.StudyCoach::SUBJECTS[$booking->subject].' مع '.$tutor->name.'.'],
                        'en' => ['New private lesson', 'Your child booked a lesson.'],
                    ], ['screen' => 'study']);
                }
            }
        }

        $fresh = DB::table('study_bookings')->find($booking->id);

        return response()->json(['data' => $this->booking($fresh, forTutor: $isTutor)]);
    }

    /** Owner: teachers waiting for approval, everyone else, and commission owed. */
    public function adminIndex(Request $request): JsonResponse
    {
        $this->owner($request);
        $tutors = DB::table('study_tutors')->orderByRaw("status = 'pending' desc")->latest('id')->limit(300)->get();
        $owed = DB::table('study_bookings')->where('commission_status', 'owed')->groupBy('tutor_id')
            ->selectRaw('tutor_id, sum(commission_lyd) as owed')->pluck('owed', 'tutor_id');

        return response()->json(['data' => [
            'tutors' => $tutors->map(fn ($t) => $this->publicTutor($t) + ['phone' => $t->phone, 'status' => $t->status, 'owed_lyd' => (float) ($owed[$t->id] ?? 0)])->values(),
            'owed_total_lyd' => (float) $owed->sum(),
        ]]);
    }

    /** Owner: approve or suspend a teacher, or mark their commission paid. */
    public function adminUpdate(Request $request, int $id, PushNotifier $push): JsonResponse
    {
        $this->owner($request);
        $tutor = DB::table('study_tutors')->find($id) ?? abort(404);
        $data = $request->validate(['action' => ['required', Rule::in(['approve', 'suspend', 'commission_paid'])]]);
        if ($data['action'] === 'commission_paid') {
            DB::table('study_bookings')->where('tutor_id', $tutor->id)->where('commission_status', 'owed')->update(['commission_status' => 'paid', 'updated_at' => now()]);
        } else {
            DB::table('study_tutors')->where('id', $tutor->id)->update(['status' => $data['action'] === 'approve' ? 'approved' : 'suspended', 'updated_at' => now()]);
            if ($data['action'] === 'approve') {
                $push->notify((int) $tutor->user_id, ['ar' => ['مبروك! 🎉', 'انقبلت كمدرّس في شات فليكس. الطلبة يقدروا يحجزوا عندك توا.'], 'en' => ['Approved 🎉', 'Students can now book you.']], ['screen' => 'study']);
            }
        }

        return $this->adminIndex($request);
    }

    private function owner(Request $request): void
    {
        abort_unless((bool) $request->user()->is_admin, 403);
    }

    /** @return array<string, mixed> */
    private function publicTutor(object $t): array
    {
        return ['id' => $t->id, 'name' => $t->name, 'bio' => $t->bio, 'subjects' => json_decode($t->subjects, true) ?: [],
            'grades' => json_decode($t->grades, true) ?: [], 'city' => $t->city, 'price_lyd' => (float) $t->price_lyd,
            'online' => (bool) $t->online, 'in_person' => (bool) $t->in_person, 'lessons' => (int) $t->lessons,
            'rating' => (int) $t->rating_count > 0 ? round($t->rating_sum / $t->rating_count, 1) : null, 'ratings' => (int) $t->rating_count];
    }

    /** @return array<string, mixed> */
    private function booking(object $b, bool $forTutor): array
    {
        $tutor = DB::table('study_tutors')->find($b->tutor_id);
        $student = DB::table('study_profiles')->where('user_id', $b->student_id)->value('nickname');

        return ['id' => $b->id, 'subject' => $b->subject, 'grade' => $b->grade, 'message' => $b->message, 'when_text' => $b->when_text,
            'minutes' => (int) $b->minutes, 'price_lyd' => (float) $b->price_lyd, 'status' => $b->status, 'rating' => $b->rating,
            'review' => $b->review, 'created_at' => $b->created_at,
            'tutor' => ['id' => $tutor?->id, 'name' => $tutor?->name,
                // The teacher's number only after they accepted.
                'phone' => in_array($b->status, ['accepted', 'done'], true) ? $tutor?->phone : null],
            'student' => $forTutor ? ['name' => $student ?: 'طالب'] : null,
            'commission_lyd' => $forTutor ? (float) $b->commission_lyd : null,
        ];
    }
}
