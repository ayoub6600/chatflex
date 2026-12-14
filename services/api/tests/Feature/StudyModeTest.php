<?php

namespace Tests\Feature;

use App\Domains\Study\StudyCoach;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class StudyModeTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function openRouter(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
    }

    private function reply(string $text): array
    {
        return ['choices' => [['message' => ['content' => $text]]], 'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 4]];
    }

    public function test_an_exam_hides_the_answers_until_it_is_submitted_then_marks_it(): void
    {
        $this->openRouter();
        Http::fake(['openrouter.ai/*' => Http::response($this->reply(implode("\n", [
            'تفضل الأسئلة:',
            '{"q":"2 + 2 = ؟","choices":["3","4","5","6"],"answer":1,"explain":"اثنين واثنين أربعة."}',
            '{"q":"الشمس نجم.","choices":["صح","غلط"],"answer":0,"explain":"الشمس نجم."}',
            '{"q":"مكرر بلا جواب صحيح","choices":["أ","ب"],"answer":5,"explain":""}',
            '{"q":"5 × 2 = ؟","choices":["10","7","25","52"],"answer":0,"explain":"خمسة في اثنين عشرة."}',
            '{"q":"مقطوع","choices":["أ"',
        ])))]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;

        $quiz = $this->withToken($token)->postJson('/api/v1/study/quizzes', ['subject' => 'math', 'grade' => 'sec3', 'topic' => 'الجمع والضرب', 'count' => 5, 'difficulty' => 'exam'])
            ->assertCreated()->assertJsonPath('data.total', 3)->assertJsonMissingPath('data.questions.0.answer')->json('data');
        Http::assertSent(fn ($request) => str_contains($request['messages'][0]['content'], 'الشهادة الثانوية') && str_contains($request['messages'][0]['content'], 'نمط امتحان'));
        $this->assertSame(1, (int) DB::table('ai_daily_attempts')->where('scope', 'account')->where('scope_id', $user->id)->value('attempts'));

        $this->withToken($token)->postJson("/api/v1/study/quizzes/{$quiz['id']}/answers", ['answers' => [1, 0]])->assertUnprocessable();
        $this->withToken($token)->postJson("/api/v1/study/quizzes/{$quiz['id']}/answers", ['answers' => [1, 1, null], 'seconds' => 40])
            ->assertOk()->assertJsonPath('data.score', 1)->assertJsonPath('data.questions.1.answer', 0)->assertJsonPath('data.questions.1.chosen', 1)
            ->assertJsonPath('data.questions.0.explain', 'اثنين واثنين أربعة.');
        // A second submit cannot change the mark.
        $this->withToken($token)->postJson("/api/v1/study/quizzes/{$quiz['id']}/answers", ['answers' => [1, 0, 0]])->assertJsonPath('data.score', 1);

        $this->withToken($token)->getJson('/api/v1/study')->assertOk()->assertJsonPath('data.stats.quizzes', 1)->assertJsonPath('data.stats.percent', 33)
            ->assertJsonPath('data.stats.streak', 1)->assertJsonPath('data.stats.subjects.0.subject', 'math');
        $other = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->app['auth']->forgetGuards();
        $this->withToken($other)->getJson("/api/v1/study/quizzes/{$quiz['id']}")->assertNotFound();
    }

    public function test_review_my_mistakes_asks_for_new_questions_on_the_ones_answered_wrong(): void
    {
        $this->openRouter();
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $this->withToken($token)->postJson('/api/v1/study/quizzes', ['subject' => 'physics', 'mistakes' => true])->assertUnprocessable()->assertJsonPath('code', 'no_mistakes');
        DB::table('study_quizzes')->insert(['user_id' => $user->id, 'subject' => 'physics', 'topic' => 'الحركة', 'difficulty' => 'medium', 'total' => 2,
            'questions' => json_encode([['q' => 'وحدة القوة؟', 'choices' => ['نيوتن', 'جول'], 'answer' => 0, 'explain' => ''], ['q' => 'وحدة الشغل؟', 'choices' => ['نيوتن', 'جول'], 'answer' => 1, 'explain' => '']]),
            'answers' => json_encode([0, 0]), 'score' => 1, 'finished_at' => now(), 'created_at' => now(), 'updated_at' => now()]);
        Http::fake(['openrouter.ai/*' => Http::response($this->reply(str_repeat('{"q":"وحدة الطاقة؟","choices":["جول","واط"],"answer":0,"explain":"الجول."}'."\n", 1)
            .'{"q":"الشغل = القوة × المسافة","choices":["صح","غلط"],"answer":true,"explain":"صح."}'."\n".'{"q":"وحدة القدرة؟","choices":["واط","جول","نيوتن"],"answer":0,"explain":"الواط."}'))]);

        $this->withToken($token)->postJson('/api/v1/study/quizzes', ['subject' => 'physics', 'mistakes' => true, 'count' => 5])
            ->assertCreated()->assertJsonPath('data.total', 3);
        Http::assertSent(fn ($request) => str_contains(json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'وحدة الشغل؟')
            && ! str_contains(json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'وحدة القوة؟'));
    }

    public function test_a_paid_unit_is_given_back_when_the_exam_cannot_be_written(): void
    {
        $this->openRouter();
        Http::fake(['openrouter.ai/*' => Http::response($this->reply('آسف ما نقدرش.'))]);
        $user = User::factory()->create();
        $planId = DB::table('plans')->insertGetId(['code' => 'm', 'name_ar' => 'شهرية', 'name_en' => 'Monthly', 'price_minor' => 15000,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => 5, 'voice_minutes' => 0, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::table('subscriptions')->insert(['user_id' => $user->id, 'plan_id' => $planId, 'starts_at' => now(), 'ends_at' => now()->addDays(30),
            'units_granted' => 5, 'units_remaining' => 5, 'price_minor' => 0, 'currency' => 'LYD', 'source' => 'test', 'created_at' => now(), 'updated_at' => now()]);

        $this->withToken($user->createToken('mobile')->plainTextToken)->postJson('/api/v1/study/quizzes', ['subject' => 'chemistry', 'topic' => 'الذرة'])
            ->assertStatus(503)->assertJsonPath('code', 'quiz_unreadable');
        $this->assertSame(5, (int) DB::table('subscriptions')->where('user_id', $user->id)->value('units_remaining'));
        $this->assertSame(0, DB::table('study_quizzes')->count());
    }

    public function test_photos_of_notes_become_a_summary_with_points_terms_and_cards_then_an_exam(): void
    {
        $this->openRouter();
        Http::fakeSequence('openrouter.ai/*')
            ->push($this->reply('الدرس الأول: الحركة. السرعة = المسافة ÷ الزمن. وحدة السرعة م/ث. التسارع هو تغير السرعة.'))
            ->push($this->reply("TITLE: الحركة\nSUMMARY: الحركة هي تغير موضع الجسم.\nوالسرعة تقيس قداش يتحرك.\n- POINT: السرعة = المسافة ÷ الزمن\nPOINT: وحدتها م/ث\nTERM: التسارع = تغير السرعة في الزمن\nCARD: شن وحدة السرعة؟ || م/ث\nTIP: احفظ القوانين بوحداتها."))
            ->push($this->reply('{"q":"وحدة السرعة؟","choices":["م/ث","كجم"],"answer":0,"explain":"م/ث."}'."\n".'{"q":"التسارع هو؟","choices":["تغير السرعة","المسافة"],"answer":0,"explain":"."}'."\n".'{"q":"السرعة = ؟","choices":["المسافة ÷ الزمن","الزمن ÷ المسافة"],"answer":0,"explain":"."}'));
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $png = base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
        $page = UploadedFile::fake()->createWithContent('page1.png', $png);

        $note = $this->withToken($token)->post('/api/v1/study/notes', ['subject' => 'physics', 'grade' => 'sec2', 'photos' => [$page, UploadedFile::fake()->createWithContent('page2.png', $png)]], ['Accept' => 'application/json'])
            ->assertCreated()->assertJsonPath('data.title', 'الحركة')->assertJsonPath('data.points.0', 'السرعة = المسافة ÷ الزمن')
            ->assertJsonPath('data.terms.0.term', 'التسارع')->assertJsonPath('data.cards.0.a', 'م/ث')->assertJsonPath('data.summary', "الحركة هي تغير موضع الجسم.\nوالسرعة تقيس قداش يتحرك.")
            ->json('data');
        Http::assertSent(fn ($request) => is_array($request['messages'][0]['content'] ?? null) && count($request['messages'][0]['content']) === 3);

        $this->withToken($token)->postJson('/api/v1/study/quizzes', ['subject' => 'physics', 'note_id' => $note['id'], 'count' => 5])
            ->assertCreated()->assertJsonPath('data.note_id', $note['id'])->assertJsonPath('data.topic', 'الحركة');
        Http::assertSent(fn ($request) => str_contains(json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'التسارع هو تغير السرعة'));

        $this->withToken($token)->postJson('/api/v1/study/notes', ['subject' => 'physics', 'text' => 'قصير'])->assertUnprocessable()->assertJsonPath('code', 'nothing_to_summarize');
        $this->withToken($token)->deleteJson("/api/v1/study/notes/{$note['id']}")->assertOk();
        $this->withToken($token)->getJson("/api/v1/study/notes/{$note['id']}")->assertNotFound();
    }

    public function test_study_chat_uses_the_tutor_rules_with_subject_and_year(): void
    {
        $this->openRouter();
        Http::fake(['openrouter.ai/*' => Http::response($this->reply('📌 المعطيات ...'))]);
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'مذاكرة', 'request_key' => 'aa64170a-8629-4d40-9294-6153cac06871'])->json('data.id');

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'حل 2x + 3 = 7', 'request_key' => '5c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a16', 'persona' => 'study', 'study_subject' => 'math', 'study_grade' => 'prep',
        ])->assertCreated();
        Http::assertSent(fn ($request) => str_contains($request['messages'][0]['content'], 'وضع الدراسة') && str_contains($request['messages'][0]['content'], 'الشهادة الإعدادية')
            && str_contains($request['messages'][0]['content'], 'الرياضيات'));
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'سلام', 'request_key' => '6c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a16', 'persona' => 'study', 'study_subject' => 'astrology',
        ])->assertUnprocessable();
    }

    public function test_the_parser_keeps_complete_questions_and_reads_true_false_booleans(): void
    {
        $coach = app(StudyCoach::class);
        $questions = $coach->parseQuestions("```json\n{\"q\":\"أ؟\",\"choices\":[\"صح\",\"غلط\"],\"answer\":false,\"explain\":\"x\"}\n{\"q\":\"أ؟\",\"choices\":[\"1\",\"2\"],\"answer\":0}\n{\"q\":\"ب {مع قوس}؟\",\"choices\":[\"1\",\"1\"],\"answer\":0}\n```", 10);
        $this->assertCount(1, $questions);
        $this->assertSame(1, $questions[0]['answer']);
    }
}
