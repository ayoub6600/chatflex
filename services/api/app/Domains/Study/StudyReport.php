<?php

namespace App\Domains\Study;

use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;

/** A student's study numbers for one week: what a parent sees, and the honour board points. */
final class StudyReport
{
    /** The honour board week starts on Saturday, like the Libyan school week. */
    public static function weekStart(): CarbonImmutable
    {
        $now = CarbonImmutable::now('Africa/Tripoli')->startOfDay();

        return $now->subDays(($now->dayOfWeek + 1) % 7)->utc();
    }

    /** @return array<string, mixed> */
    public function week(int $studentId): array
    {
        $since = now()->subDays(7);
        $quizzes = DB::table('study_quizzes')->where('user_id', $studentId)->whereNotNull('finished_at')->where('finished_at', '>=', $since)
            ->get(['subject', 'score', 'total', 'mode', 'seconds']);
        $bySubject = $quizzes->groupBy('subject')->map(fn ($rows, $subject) => [
            'subject' => $subject, 'quizzes' => $rows->count(),
            'percent' => (int) round(100 * $rows->sum('score') / max(1, $rows->sum('total'))),
        ])->values();
        $plan = DB::table('study_plans')->where('user_id', $studentId)->first();
        $planDays = $plan === null ? [] : (json_decode($plan->days, true) ?: []);
        $pastDays = array_filter($planDays, fn ($d) => $d['date'] <= CarbonImmutable::now('Africa/Tripoli')->toDateString());

        return [
            'quizzes' => $quizzes->count(),
            'questions' => (int) $quizzes->sum('total'),
            'percent' => $quizzes->sum('total') > 0 ? (int) round(100 * $quizzes->sum('score') / $quizzes->sum('total')) : null,
            'minutes' => (int) round($quizzes->sum('seconds') / 60),
            'notes' => DB::table('study_notes')->where('user_id', $studentId)->where('created_at', '>=', $since)->count(),
            'papers' => DB::table('study_reviews')->where('user_id', $studentId)->where('created_at', '>=', $since)->count(),
            'cards_reviewed' => (int) DB::table('study_cards')->where('user_id', $studentId)->where('updated_at', '>=', $since)->where('reviews', '>', 0)->count(),
            'streak' => app(StudyCoach::class)->streak($studentId),
            'subjects' => $bySubject,
            'plan' => $plan === null ? null : ['exam_date' => $plan->exam_date,
                'done' => count(array_filter($pastDays, fn ($d) => $d['done'])), 'due' => count($pastDays)],
        ];
    }
}
