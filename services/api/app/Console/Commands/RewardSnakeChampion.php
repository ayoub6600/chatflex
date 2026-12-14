<?php

namespace App\Console\Commands;

use App\Domains\Notifications\PushNotifier;
use App\Http\Controllers\Api\V1\PicturesController;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

/** Monday morning: last week's best snake player gets free messages, once. */
class RewardSnakeChampion extends Command
{
    protected $signature = 'games:snake-reward';

    protected $description = "Give last week's snake champion their bonus messages";

    public function handle(PushNotifier $push): int
    {
        $week = PicturesController::week(now('Africa/Tripoli')->subWeek());
        $prize = (int) config('chatflex.images.snake_prize');
        $winner = DB::table('snake_scores')->where('week', $week)->where('best', '>=', 5)
            ->orderByDesc('best')->orderBy('updated_at')->first();
        if ($winner === null || $prize <= 0 || DB::table('snake_scores')->where('week', $week)->whereNotNull('rewarded_at')->exists()) {
            $this->info('Nothing to reward.');

            return self::SUCCESS;
        }
        DB::transaction(function () use ($winner, $prize) {
            DB::table('snake_scores')->where('id', $winner->id)->update(['rewarded_at' => now()]);
            DB::table('users')->where('id', $winner->user_id)->increment('bonus_messages', $prize);
        });
        $push->notify((int) $winner->user_id, [
            'ar' => ['بطل الدودة 🏆🐍', "طلعت الأول في الأسبوع بـ{$winner->best} تفاحة! زدناك {$prize} رسالة هدية."],
            'en' => ['Snake champion 🏆🐍', "You were first this week with {$winner->best} apples! {$prize} free messages added."],
        ], ['screen' => 'chat']);
        $this->info('Rewarded user '.$winner->user_id.'.');

        return self::SUCCESS;
    }
}
