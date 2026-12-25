<?php

namespace App\Console\Commands;

use App\Domains\Memory\PersonalMemory;
use App\Domains\Notifications\PushNotifier;
use App\Domains\Octopus\OctopusLook;
use App\Models\User;
use Illuminate\Console\Command;

/** «ذاكرة الحياة»: the reminders the octopus set by itself (appointments, birthdays…) go to the phone on time. */
class SendLifeReminders extends Command
{
    protected $signature = 'memory:remind';

    protected $description = 'Send the life-memory reminders that are due';

    public function handle(PersonalMemory $memory, PushNotifier $push, OctopusLook $looks): int
    {
        $sent = 0;
        foreach ($memory->claimDue() as $due) {
            $name = $looks->callName(User::find($due['user_id']));
            $push->notify($due['user_id'], [
                'ar' => ['⏰ '.($name ?? 'الأخطبوط').' يفكّرك', $due['text']],
                'en' => ['⏰ A reminder from '.($name ?? 'your octopus'), $due['text']],
            ], ['screen' => 'memory', 'memory_id' => $due['id']]);
            $sent++;
        }
        $this->info("Sent {$sent} reminders.");

        return self::SUCCESS;
    }
}
