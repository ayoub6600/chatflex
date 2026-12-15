<?php

namespace App\Console\Commands;

use App\Domains\Notifications\PushNotifier;
use App\Domains\Study\StudyReport;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

/** Friday evening: each parent gets their child's study week in one notification. */
class SendParentReports extends Command
{
    protected $signature = 'study:parents-weekly';

    protected $description = 'Send parents the weekly study summary of the children who shared it';

    public function handle(PushNotifier $push, StudyReport $report): int
    {
        $sent = 0;
        $links = DB::table('study_guardians as g')->leftJoin('study_profiles as p', 'p.user_id', '=', 'g.student_id')
            ->join('users as u', 'u.id', '=', 'g.student_id')
            ->where(fn ($q) => $q->whereNull('g.weekly_sent_at')->orWhere('g.weekly_sent_at', '<', now()->subDays(6)))
            ->limit(2000)->get(['g.id', 'g.guardian_id', 'g.student_id', 'u.name', 'p.nickname']);
        foreach ($links as $link) {
            if (DB::table('study_guardians')->where('id', $link->id)->where(fn ($q) => $q->whereNull('weekly_sent_at')->orWhere('weekly_sent_at', '<', now()->subDays(6)))
                ->update(['weekly_sent_at' => now()]) !== 1) {
                continue;
            }
            $week = $report->week((int) $link->student_id);
            $name = $link->name ?: ($link->nickname ?: 'ولدك');
            $body = $week['quizzes'] === 0
                ? "{$name} ما عملش امتحانات هالأسبوع. شجّعه يبدا ولو بامتحان قصير 💪"
                : "{$name}: {$week['quizzes']} امتحانات، معدّل {$week['percent']}%، {$week['streak']} أيام مذاكرة ورا بعض.";
            $push->notify((int) $link->guardian_id, [
                'ar' => ['📊 تقرير المذاكرة الأسبوعي', $body],
                'en' => ['📊 Weekly study report', "{$name}: {$week['quizzes']} exams this week."],
            ], ['screen' => 'study']);
            $sent++;
        }
        $this->info("Sent {$sent} reports.");

        return self::SUCCESS;
    }
}
