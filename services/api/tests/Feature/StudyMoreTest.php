<?php

namespace Tests\Feature;

use App\Domains\Study\StudyCoach;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class StudyMoreTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function as(User $user): static
    {
        $this->app['auth']->forgetGuards();

        return $this->withToken($user->createToken('mobile')->plainTextToken);
    }

    private function giveUnits(User $user, int $units): void
    {
        $planId = DB::table('plans')->insertGetId(['code' => 'm'.$user->id, 'name_ar' => 'شهرية', 'name_en' => 'Monthly', 'price_minor' => 15000,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => $units, 'voice_minutes' => 0, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::table('subscriptions')->insert(['user_id' => $user->id, 'plan_id' => $planId, 'starts_at' => now(), 'ends_at' => now()->addDays(30),
            'units_granted' => $units, 'units_remaining' => $units, 'price_minor' => 0, 'currency' => 'LYD', 'source' => 'test', 'created_at' => now(), 'updated_at' => now()]);
    }

    public function test_the_owner_adds_a_real_past_paper_checks_it_and_students_practise_in_its_style(): void
    {
        $owner = User::factory()->create(['is_admin' => true]);
        $student = User::factory()->create();
        $paper = [
            'subject' => 'math', 'grade' => 'sec3', 'track' => 'science', 'year' => 2024, 'session' => 'first',
            'source' => 'نسخة الوزارة الرسمية', 'text' => 'السؤال الأول: أوجد قيمة x إذا كان 2x + 3 = 7. السؤال الثاني: عرّف السرعة.',
        ];
        $this->as($student)->postJson('/api/v1/study/admin/bank', $paper)->assertForbidden();
        $id = $this->as($owner)->postJson('/api/v1/study/admin/bank', $paper)->assertCreated()
            ->assertJsonPath('data.status', 'draft')->assertJsonPath('data.questions_count', 3)
            ->assertJsonPath('data.title', 'الرياضيات – الشهادة الثانوية (القسم العلمي) 2024 الدور الأول')->json('data.id');

        // Drafts stay with the owner until checked.
        $this->as($student)->getJson('/api/v1/study/bank')->assertOk()->assertJsonCount(0, 'data.papers');
        $this->as($student)->getJson("/api/v1/study/bank/{$id}")->assertNotFound();

        $this->as($owner)->patchJson("/api/v1/study/admin/bank/{$id}", ['questions' => ['أوجد قيمة x إذا كان 2x + 3 = 7', 'عرّف السرعة'], 'status' => 'published'])
            ->assertOk()->assertJsonPath('data.questions_count', 2);
        $this->as($student)->getJson('/api/v1/study/bank?grade=sec3&subject=math')->assertOk()->assertJsonPath('data.papers.0.id', $id)
            ->assertJsonPath('data.papers.0.best', null);
        $this->as($student)->getJson("/api/v1/study/bank/{$id}")->assertOk()->assertJsonPath('data.questions.1', 'عرّف السرعة');

        $quiz = $this->as($student)->postJson('/api/v1/study/quizzes', ['subject' => 'math', 'grade' => 'sec3', 'bank_paper_id' => $id, 'count' => 5])
            ->assertCreated()->json('data');
        $this->assertSame($id, (int) DB::table('study_quizzes')->where('id', $quiz['id'])->value('bank_paper_id'));
        $this->as($student)->postJson("/api/v1/study/quizzes/{$quiz['id']}/answers", ['answers' => array_fill(0, $quiz['total'], 1)])->assertOk();
        $this->assertNotNull($this->as($student)->getJson('/api/v1/study/bank')->json('data.papers.0.best'));
    }

    public function test_a_teacher_is_approved_booked_accepted_and_rated_and_the_commission_is_recorded(): void
    {
        $owner = User::factory()->create(['is_admin' => true]);
        [$teacher, $student, $stranger] = [User::factory()->create(), User::factory()->create(), User::factory()->create()];
        $this->as($teacher)->putJson('/api/v1/study/tutors/me', [
            'name' => 'أستاذ محمد', 'bio' => 'مدرّس رياضيات للشهادة الثانوية من 10 سنين، نشرح بالراحة وبالأمثلة.',
            'subjects' => ['math', 'physics'], 'grades' => ['sec3'], 'city' => 'طرابلس', 'price_lyd' => 40,
            'online' => true, 'in_person' => false, 'phone' => '+218911234567', 'accept_terms' => true,
        ])->assertOk()->assertJsonPath('data.tutor.status', 'pending');
        $this->as($student)->getJson('/api/v1/study/tutors')->assertJsonCount(0, 'data.tutors');

        $tutorId = DB::table('study_tutors')->value('id');
        $this->as($student)->patchJson("/api/v1/study/admin/tutors/{$tutorId}", ['action' => 'approve'])->assertForbidden();
        $this->as($owner)->patchJson("/api/v1/study/admin/tutors/{$tutorId}", ['action' => 'approve'])->assertOk();
        $this->as($student)->getJson('/api/v1/study/tutors?subject=math&grade=sec3')->assertJsonPath('data.tutors.0.name', 'أستاذ محمد')
            ->assertJsonMissingPath('data.tutors.0.phone');

        $booking = $this->as($student)->postJson("/api/v1/study/tutors/{$tutorId}/bookings", ['subject' => 'math', 'message' => 'نبي نراجع التكامل', 'minutes' => 90])
            ->assertCreated()->assertJsonPath('data.price_lyd', 60)->assertJsonPath('data.tutor.phone', null)->json('data.id');
        $this->as($student)->postJson("/api/v1/study/tutors/{$tutorId}/bookings", ['subject' => 'chemistry', 'message' => 'كيمياء'])->assertUnprocessable();
        $this->as($stranger)->patchJson("/api/v1/study/bookings/{$booking}", ['action' => 'accept'])->assertNotFound();
        $this->as($student)->patchJson("/api/v1/study/bookings/{$booking}", ['action' => 'accept'])->assertStatus(409);

        $this->as($teacher)->patchJson("/api/v1/study/bookings/{$booking}", ['action' => 'accept'])->assertOk()->assertJsonPath('data.status', 'accepted');
        $this->as($student)->getJson('/api/v1/study/bookings')->assertJsonPath('data.0.tutor.phone', '+218911234567');
        $this->as($teacher)->patchJson("/api/v1/study/bookings/{$booking}", ['action' => 'done'])->assertOk()->assertJsonPath('data.commission_lyd', 9);
        $this->as($student)->patchJson("/api/v1/study/bookings/{$booking}", ['action' => 'rate', 'rating' => 5, 'review' => 'ممتاز'])->assertOk();
        $this->as($student)->patchJson("/api/v1/study/bookings/{$booking}", ['action' => 'rate', 'rating' => 1])->assertStatus(409);

        $this->as($teacher)->getJson('/api/v1/study/tutors/me')->assertJsonPath('data.owed_lyd', 9)->assertJsonPath('data.tutor.rating', 5)
            ->assertJsonPath('data.tutor.lessons', 1);
        $this->as($owner)->getJson('/api/v1/study/admin/tutors')->assertJsonPath('data.owed_total_lyd', 9);
        $this->as($owner)->patchJson("/api/v1/study/admin/tutors/{$tutorId}", ['action' => 'commission_paid'])->assertJsonPath('data.owed_total_lyd', 0);
    }

    public function test_a_recorded_lecture_becomes_a_summary_and_costs_one_message_per_block(): void
    {
        $student = User::factory()->create();
        $audio = fn () => UploadedFile::fake()->createWithContent('lecture.wav', "RIFF\x24\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00\x80\x3e\x00\x00\x00\x7d\x00\x00\x02\x00\x10\x00data\x00\x00\x00\x00");

        config(['chatflex.openai.api_key' => '']);
        $this->as($student)->post('/api/v1/study/lectures', ['subject' => 'medicine', 'seconds' => 600, 'audio' => $audio()], ['Accept' => 'application/json'])
            ->assertStatus(503)->assertJsonPath('code', 'lecture_unavailable');

        config(['chatflex.openai.api_key' => 'test-key']);
        Http::fake(['api.openai.com/v1/audio/transcriptions' => Http::response(['text' => 'اليوم نتكلم على الجهاز الدوري والقلب وضغط الدم.', 'duration' => 2400.4])]);
        $this->as($student)->post('/api/v1/study/lectures', ['subject' => 'medicine', 'seconds' => 2400, 'audio' => $audio()], ['Accept' => 'application/json'])
            ->assertStatus(402)->assertJsonPath('code', 'lecture_too_long');
        Http::assertNothingSent();

        $this->giveUnits($student, 5);
        $this->as($student)->post('/api/v1/study/lectures', ['subject' => 'medicine', 'seconds' => 2400, 'audio' => $audio()], ['Accept' => 'application/json'])
            ->assertCreated()->assertJsonPath('data.kind', 'lecture')->assertJsonPath('data.audio_seconds', 2401)->assertJsonPath('data.title', 'درس تجريبي');
        $this->assertSame(2, (int) DB::table('subscriptions')->where('user_id', $student->id)->value('units_remaining'));
        Http::assertSent(fn ($request) => $request->url() === 'https://api.openai.com/v1/audio/transcriptions');
    }

    public function test_the_research_helper_never_invents_references(): void
    {
        $this->assertStringContainsString('ممنوع تخترع مراجع', StudyCoach::chatInstruction('research', 'uni'));
        $this->assertStringNotContainsString('ممنوع تخترع مراجع', StudyCoach::chatInstruction('math', 'uni'));
    }
}
