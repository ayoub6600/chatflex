<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class StudySocialTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function as(User $user): static
    {
        $this->app['auth']->forgetGuards();

        return $this->withToken($user->createToken('mobile')->plainTextToken);
    }

    private function finishedQuiz(User $user, int $score, int $total = 5, string $subject = 'math'): int
    {
        return DB::table('study_quizzes')->insertGetId(['user_id' => $user->id, 'subject' => $subject, 'topic' => 'الجبر', 'difficulty' => 'medium',
            'questions' => json_encode(array_fill(0, $total, ['q' => 'س؟', 'choices' => ['أ', 'ب'], 'answer' => 0, 'explain' => ''])),
            'answers' => json_encode(array_fill(0, $total, 0)), 'score' => $score, 'total' => $total, 'seconds' => 60,
            'finished_at' => now(), 'created_at' => now(), 'updated_at' => now()]);
    }

    public function test_a_friend_takes_the_same_questions_with_a_code_and_both_see_the_ranking(): void
    {
        [$sara, $ali] = [User::factory()->create(), User::factory()->create()];
        $this->as($sara)->putJson('/api/v1/study/profile', ['nickname' => 'سارة', 'city' => 'مصراتة'])->assertOk();
        $this->as($sara)->putJson('/api/v1/study/profile', ['nickname' => 'x', 'city' => 'باريس'])->assertUnprocessable();
        $quiz = $this->finishedQuiz($sara, 4);

        $code = $this->as($sara)->postJson('/api/v1/study/challenges', ['quiz_id' => $quiz])->assertCreated()
            ->assertJsonPath('data.mine', true)->assertJsonPath('data.players.0.score', 4)->json('data.code');
        $this->as($ali)->postJson('/api/v1/study/challenges', ['quiz_id' => $quiz])->assertNotFound();

        $joined = $this->as($ali)->postJson("/api/v1/study/challenges/{$code}/join")->assertOk()->json('data.quiz_id');
        $this->as($ali)->postJson("/api/v1/study/challenges/{$code}/join")->assertJsonPath('data.quiz_id', $joined);
        $this->as($ali)->getJson("/api/v1/study/quizzes/{$joined}")->assertOk()->assertJsonPath('data.total', 5)->assertJsonMissingPath('data.questions.0.answer');
        $this->as($ali)->postJson("/api/v1/study/quizzes/{$joined}/answers", ['answers' => [0, 0, 0, 0, 0], 'seconds' => 30])->assertJsonPath('data.score', 5);

        $this->as($sara)->getJson('/api/v1/study/challenges/'.strtolower($code))->assertOk()
            ->assertJsonPath('data.players.0.nickname', 'طالب')->assertJsonPath('data.players.0.score', 5)
            ->assertJsonPath('data.players.1.nickname', 'سارة')->assertJsonPath('data.players.1.me', true);
        $this->assertSame(0, (int) DB::table('ai_daily_attempts')->sum('attempts'));

        DB::table('study_challenges')->update(['expires_at' => now()->subMinute()]);
        $this->as(User::factory()->create())->postJson("/api/v1/study/challenges/{$code}/join")->assertStatus(410);
    }

    public function test_the_honour_board_ranks_this_weeks_points_by_city_with_nicknames_only(): void
    {
        [$a, $b, $c] = [User::factory()->create(), User::factory()->create(), User::factory()->create()];
        $this->as($a)->putJson('/api/v1/study/profile', ['nickname' => 'نجم طرابلس', 'city' => 'طرابلس', 'school' => 'مدرسة الأمل'])->assertOk();
        $this->as($b)->putJson('/api/v1/study/profile', ['nickname' => 'بطل', 'city' => 'بنغازي'])->assertOk();
        $this->as($c)->putJson('/api/v1/study/profile', ['nickname' => 'شاطر', 'city' => 'طرابلس', 'school' => 'الامل مدرسة'])->assertOk();
        $this->finishedQuiz($a, 3);
        $this->finishedQuiz($b, 5);
        $this->finishedQuiz($c, 4);
        $this->finishedQuiz($c, 2);
        $old = $this->finishedQuiz($a, 5);
        DB::table('study_quizzes')->where('id', $old)->update(['finished_at' => now()->subDays(9)]);

        $this->as($a)->getJson('/api/v1/study/leaderboard')->assertOk()->assertJsonPath('data.top.0.nickname', 'شاطر')
            ->assertJsonPath('data.top.0.points', 6)->assertJsonPath('data.me.rank', 3)->assertJsonMissingPath('data.top.0.user_id');
        $this->as($a)->getJson('/api/v1/study/leaderboard?scope=city')->assertJsonCount(2, 'data.top')->assertJsonPath('data.me.rank', 2);
        $this->as($b)->getJson('/api/v1/study/leaderboard?scope=school')->assertJsonCount(0, 'data.top');
    }

    public function test_a_parent_sees_a_childs_week_only_after_the_child_shares_a_code(): void
    {
        [$child, $parent] = [User::factory()->create(['name' => 'محمد']), User::factory()->create()];
        $this->finishedQuiz($child, 4);
        $this->as($parent)->postJson('/api/v1/study/children', ['code' => 'NOPE1234'])->assertUnprocessable();

        $code = $this->as($child)->postJson('/api/v1/study/parent-code')->assertOk()->json('data.code');
        $this->as($child)->postJson('/api/v1/study/children', ['code' => $code])->assertUnprocessable();
        $this->as($parent)->postJson('/api/v1/study/children', ['code' => strtolower($code)])->assertCreated()
            ->assertJsonPath('data.0.name', 'محمد')->assertJsonPath('data.0.week.quizzes', 1)->assertJsonPath('data.0.week.percent', 80);
        $this->as(User::factory()->create())->postJson('/api/v1/study/children', ['code' => $code])->assertUnprocessable();

        DB::table('push_devices')->insert(['user_id' => $parent->id, 'token' => str_repeat('b', 64), 'environment' => 'production', 'locale' => 'ar', 'created_at' => now(), 'updated_at' => now()]);
        $this->artisan('study:parents-weekly')->expectsOutput('Sent 1 reports.')->assertSuccessful();
        $this->artisan('study:parents-weekly')->expectsOutput('Sent 0 reports.')->assertSuccessful();

        $link = $this->as($child)->getJson('/api/v1/study/guardians')->assertJsonCount(1, 'data')->json('data.0.id');
        $this->as($child)->deleteJson("/api/v1/study/guardians/{$link}")->assertOk();
        $this->as($parent)->getJson('/api/v1/study/children')->assertJsonCount(0, 'data');
    }
}
