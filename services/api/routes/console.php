<?php

use App\Models\User;
use Illuminate\Foundation\Inspiring;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schedule;

Artisan::command('inspire', function () {
    $this->comment(Inspiring::quote());
})->purpose('Display an inspiring quote');

Artisan::command('chatflex:admin {email} {--revoke}', function () {
    $user = User::where('email', mb_strtolower(trim($this->argument('email'))))->first();
    if (! $user) {
        $this->error('Existing account not found.');

        return 1;
    }
    $grant = ! $this->option('revoke');
    if (! $this->confirm($grant ? 'Grant this account admin access?' : 'Revoke this account admin access?', false)) {
        return 1;
    }
    DB::transaction(function () use ($user, $grant) {
        $user->is_admin = $grant;
        $user->save();
        DB::table('admin_audit_events')->insert(['user_id' => $user->id, 'event' => $grant ? 'role.granted.console' : 'role.revoked.console', 'created_at' => now()]);
    });
    $this->info('Admin role updated.');

    return 0;
})->purpose('Grant or revoke admin access for an existing account with explicit console confirmation');

Schedule::command('chatflex:speech-prune')->everyFiveMinutes()->withoutOverlapping();
Schedule::command('plans:remind')->hourly()->withoutOverlapping();
Schedule::command('games:snake-reward')->weeklyOn(1, '00:10')->timezone('Africa/Tripoli')->withoutOverlapping();
Schedule::command('moamalat:reconcile')->everyTwoMinutes()->withoutOverlapping(10);
Schedule::command('rates:lyd')->everyMinute()->withoutOverlapping(2);
Schedule::command('market:watch')->everyMinute()->withoutOverlapping(2);
Schedule::command('memory:remind')->everyMinute()->withoutOverlapping(2);
Schedule::command('study:remind')->everyFifteenMinutes()->withoutOverlapping(5);
Schedule::command('study:parents-weekly')->weeklyOn(5, '17:00')->timezone('Africa/Tripoli')->withoutOverlapping();
Schedule::command('tasks:run')->everyMinute()->withoutOverlapping(5);
// Nano Libo: a new LoRA run once 200 new approved pictures came in and 14 days passed; blind-test pairs a few at a time.
Schedule::command('nano-libo:train')->dailyAt('03:20')->timezone('Africa/Tripoli')->withoutOverlapping();
Schedule::command('nano-libo:eval')->everyMinute()->withoutOverlapping(5);
