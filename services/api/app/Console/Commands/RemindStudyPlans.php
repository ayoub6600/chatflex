<?php

namespace App\Console\Commands;

use App\Domains\Notifications\PushNotifier;
use App\Domains\Study\StudyCoach;
use App\Domains\Study\StudyTools;
use Carbon\CarbonImmutable;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

/** At the hour the student picked (Libya time), once a day: today's lessons from their study plan. */
class RemindStudyPlans extends Command
{
    protected $signature = 'study:remind';

    protected $description = 'Send each student today\'s tasks from their study plan';

    public function handle(PushNotifier $push): int
    {
        $now = CarbonImmutable::now('Africa/Tripoli');
        $sent = 0;
        $plans = DB::table('study_plans')->where('remind_hour', $now->hour)->where('exam_date', '>=', $now->toDateString())
            ->where(fn ($q) => $q->whereNull('reminded_on')->orWhere('reminded_on', '<', $now->toDateString()))->limit(2000)->get();
        foreach ($plans as $plan) {
            $today = StudyTools::today($plan);
            $claimed = DB::table('study_plans')->where('id', $plan->id)->where(fn ($q) => $q->whereNull('reminded_on')->orWhere('reminded_on', '<', $now->toDateString()))
                ->update(['reminded_on' => $now->toDateString()]);
            if ($claimed !== 1 || $today === null || $today['done']) {
                continue;
            }
            $left = (int) $now->startOfDay()->diffInDays(CarbonImmutable::parse($plan->exam_date, 'Africa/Tripoli'), false);
            $first = $today['tasks'][0] ?? null;
            $what = $first === null ? '' : (StudyCoach::SUBJECTS[$first['subject']] ?? '').': '.$first['text'];
            $more = count($today['tasks']) > 1 ? ' و'.(count($today['tasks']) - 1).' مهام ثانية' : '';
            $push->notify((int) $plan->user_id, [
                'ar' => ["📚 مذاكرة اليوم (باقي {$left} يوم)", $what.$more.'. يلا نبدو 💪'],
                'en' => ["📚 Today's study ({$left} days left)", count($today['tasks']).' tasks are waiting. Let\'s go 💪'],
            ], ['screen' => 'study']);
            $sent++;
        }
        $this->info("Reminded {$sent} students.");

        return self::SUCCESS;
    }
}
