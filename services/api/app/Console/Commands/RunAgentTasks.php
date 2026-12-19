<?php

namespace App\Console\Commands;

use App\Domains\Agent\AgentTasks;
use Illuminate\Console\Command;

/**
 * «مهام تخدم وحدها»: gives the customers' long tasks one step each, in turn, for under a minute.
 * One process at a time (the scheduler won't overlap it), and it steps aside when the shared
 * server is busy so the real apps on it are never slowed.
 */
class RunAgentTasks extends Command
{
    protected $signature = 'tasks:run {--seconds=45 : How long to keep working}';

    protected $description = 'Advance background agent tasks a step at a time';

    public function handle(AgentTasks $tasks): int
    {
        if (! config('chatflex.agent_tasks.enabled', true)) {
            return self::SUCCESS;
        }
        $until = microtime(true) + max(1, (int) $this->option('seconds'));
        $steps = 0;
        while (microtime(true) < $until) {
            if (AgentTasks::serverBusy()) {
                $this->info('Server busy, tasks wait.');
                break;
            }
            $task = $tasks->next();
            if ($task === null) {
                break;
            }
            $tasks->step($task);
            $steps++;
        }
        $this->info("Agent tasks: {$steps} steps.");

        return self::SUCCESS;
    }
}
