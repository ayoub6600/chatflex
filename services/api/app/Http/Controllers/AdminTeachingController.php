<?php

namespace App\Http\Controllers;

use App\Domains\Notifications\PushNotifier;
use App\Models\Message;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Owner console endpoints for teaching the assistant the Libyan dialect and
 * answering the questions it could not understand.
 */
class AdminTeachingController extends Controller
{
    public function escalations(Request $request): JsonResponse
    {
        $data = $request->validate(['status' => ['sometimes', 'in:pending,answered,dismissed']]);
        $rows = DB::table('ai_escalations')->where('status', $data['status'] ?? 'pending')
            ->orderBy(($data['status'] ?? 'pending') === 'pending' ? 'id' : 'updated_at', ($data['status'] ?? 'pending') === 'pending' ? 'asc' : 'desc')
            ->limit(100)->get(['id', 'conversation_id', 'question', 'reason', 'status', 'owner_answer', 'answered_at', 'created_at']);

        return $this->noStore(['data' => $rows, 'meta' => ['pending' => DB::table('ai_escalations')->where('status', 'pending')->count()]]);
    }

    public function answer(Request $request, int $id): JsonResponse
    {
        $data = $request->validate([
            'answer' => ['required', 'string', 'min:2', 'max:2000'],
            'phrase' => ['sometimes', 'nullable', 'string', 'max:500'],
            'reply_to_customer' => ['required', 'boolean'],
            'customer_reply' => ['sometimes', 'nullable', 'string', 'max:2000'],
        ]);
        if ($data['reply_to_customer'] && trim((string) ($data['customer_reply'] ?? '')) === '') {
            throw ValidationException::withMessages(['customer_reply' => 'A reply is required when replying to the customer.']);
        }
        $ownerId = Auth::guard('web')->id();
        $result = DB::transaction(function () use ($id, $data, $ownerId) {
            $escalation = DB::table('ai_escalations')->where('id', $id)->lockForUpdate()->first();
            if (! $escalation) {
                return 'missing';
            }
            if ($escalation->status !== 'pending') {
                return 'closed';
            }
            $replyId = null;
            if ($data['reply_to_customer']) {
                $reply = new Message(['role' => 'assistant', 'content' => trim($data['customer_reply'])]);
                $reply->conversation_id = $escalation->conversation_id;
                $reply->save();
                DB::table('conversations')->where('id', $escalation->conversation_id)->update(['updated_at' => now()]);
                $replyId = $reply->id;
            }
            $phrase = trim((string) ($data['phrase'] ?? '')) !== '' ? trim($data['phrase']) : mb_substr(trim($escalation->question), 0, 500);
            $lessonId = DB::table('dialect_lessons')->insertGetId([
                'phrase' => $phrase, 'guidance' => trim($data['answer']), 'active' => true, 'source' => 'escalation',
                'escalation_id' => $escalation->id, 'created_by' => $ownerId, 'updated_by' => $ownerId,
                'created_at' => now(), 'updated_at' => now(),
            ]);
            DB::table('ai_escalations')->where('id', $id)->update([
                'status' => 'answered', 'owner_answer' => trim($data['answer']), 'answered_by' => $ownerId,
                'answered_at' => now(), 'reply_message_id' => $replyId, 'updated_at' => now(),
            ]);
            $this->audit('teaching.escalation.answered', ['escalation_id' => $id, 'lesson_id' => $lessonId, 'replied' => $replyId !== null]);
            if ($replyId !== null) {
                $customer = (int) DB::table('conversations')->where('id', $escalation->conversation_id)->value('user_id');
                $preview = mb_substr(trim($data['customer_reply']), 0, 120);
                app(PushNotifier::class)->notify($customer, [
                    'ar' => ['ردّينا على سؤالك 🐙', $preview], 'en' => ['We answered your question 🐙', $preview],
                ], ['screen' => 'chat', 'conversation_id' => (int) $escalation->conversation_id]);
            }

            return $lessonId;
        });
        if ($result === 'missing') {
            abort(404);
        }
        if ($result === 'closed') {
            return $this->noStore(['code' => 'escalation_closed'], 409);
        }

        return $this->noStore(['data' => $this->lesson($result)]);
    }

    public function dismiss(int $id): JsonResponse
    {
        $updated = DB::transaction(function () use ($id) {
            $count = DB::table('ai_escalations')->where('id', $id)->where('status', 'pending')
                ->update(['status' => 'dismissed', 'answered_by' => Auth::guard('web')->id(), 'answered_at' => now(), 'updated_at' => now()]);
            if ($count === 1) {
                $this->audit('teaching.escalation.dismissed', ['escalation_id' => $id]);
            }

            return $count;
        });
        if ($updated !== 1) {
            abort_unless(DB::table('ai_escalations')->where('id', $id)->exists(), 404);

            return $this->noStore(['code' => 'escalation_closed'], 409);
        }

        return $this->noStore(['data' => ['id' => $id, 'status' => 'dismissed']]);
    }

    public function lessons(Request $request): JsonResponse
    {
        $data = $request->validate(['q' => ['sometimes', 'nullable', 'string', 'max:120']]);
        $query = DB::table('dialect_lessons')->orderByDesc('id')->limit(200);
        $search = trim($data['q'] ?? '');
        if ($search !== '') {
            $pattern = '%'.str_replace(['!', '%', '_'], ['!!', '!%', '!_'], $search).'%';
            $query->where(fn ($builder) => $builder->whereRaw("phrase LIKE ? ESCAPE '!'", [$pattern])
                ->orWhereRaw("guidance LIKE ? ESCAPE '!'", [$pattern]));
        }

        return $this->noStore(['data' => $query->get(['id', 'phrase', 'guidance', 'active', 'source', 'updated_at'])
            ->map(fn ($row) => $this->shape($row))]);
    }

    public function storeLesson(Request $request): JsonResponse
    {
        $data = $this->validateLesson($request);
        $ownerId = Auth::guard('web')->id();
        $id = DB::transaction(function () use ($data, $ownerId) {
            $id = DB::table('dialect_lessons')->insertGetId([
                'phrase' => trim($data['phrase']), 'guidance' => trim($data['guidance']), 'active' => $data['active'] ?? true,
                'source' => 'owner', 'created_by' => $ownerId, 'updated_by' => $ownerId, 'created_at' => now(), 'updated_at' => now(),
            ]);
            $this->audit('teaching.lesson.created', ['lesson_id' => $id]);

            return $id;
        });

        return $this->noStore(['data' => $this->lesson($id)], 201);
    }

    public function updateLesson(Request $request, int $id): JsonResponse
    {
        abort_unless(DB::table('dialect_lessons')->where('id', $id)->exists(), 404);
        $data = $this->validateLesson($request);
        DB::transaction(function () use ($id, $data) {
            DB::table('dialect_lessons')->where('id', $id)->update([
                'phrase' => trim($data['phrase']), 'guidance' => trim($data['guidance']), 'active' => $data['active'] ?? true,
                'updated_by' => Auth::guard('web')->id(), 'updated_at' => now(),
            ]);
            $this->audit('teaching.lesson.updated', ['lesson_id' => $id, 'active' => $data['active'] ?? true]);
        });

        return $this->noStore(['data' => $this->lesson($id)]);
    }

    /** The owner's own chat messages that the assistant imitates. */
    public function samples(): JsonResponse
    {
        return $this->noStore(['data' => DB::table('owner_style_samples')->orderByDesc('id')->limit(200)
            ->get(['id', 'text', 'mood', 'active', 'created_at'])
            ->map(fn ($row) => ['id' => (int) $row->id, 'text' => $row->text, 'mood' => $row->mood, 'active' => (bool) $row->active, 'created_at' => $row->created_at])]);
    }

    public function updateSample(Request $request, int $id): JsonResponse
    {
        $data = $request->validate(['active' => ['required', 'boolean']]);
        abort_unless(DB::table('owner_style_samples')->where('id', $id)->exists(), 404);
        DB::transaction(function () use ($id, $data) {
            DB::table('owner_style_samples')->where('id', $id)->update(['active' => $data['active'], 'updated_at' => now()]);
            $this->audit('teaching.sample.updated', ['sample_id' => $id, 'active' => $data['active']]);
        });

        return $this->noStore(['data' => ['id' => $id, 'active' => (bool) $data['active']]]);
    }

    /** Active lessons as chat examples, ready for a future fine-tuning dataset. */
    public function export(): JsonResponse
    {
        $rows = DB::table('dialect_lessons')->where('active', true)->orderBy('id')->limit(5000)->get(['id', 'phrase', 'guidance']);
        $this->audit('teaching.lessons.exported', ['count' => $rows->count()]);

        $samples = DB::table('owner_style_samples')->where('active', true)->orderBy('id')->limit(5000)->get(['id', 'text', 'mood']);

        return $this->noStore(['data' => $rows->map(fn ($row) => ['lesson_id' => (int) $row->id, 'messages' => [
            ['role' => 'user', 'content' => $row->phrase],
            ['role' => 'assistant', 'content' => $row->guidance],
        ]]), 'style_samples' => $samples->map(fn ($row) => ['sample_id' => (int) $row->id, 'text' => $row->text, 'mood' => $row->mood])]);
    }

    /** @return array{phrase: string, guidance: string, active?: bool} */
    private function validateLesson(Request $request): array
    {
        return $request->validate([
            'phrase' => ['required', 'string', 'min:2', 'max:500'],
            'guidance' => ['required', 'string', 'min:2', 'max:2000'],
            'active' => ['sometimes', 'boolean'],
        ]);
    }

    /** @return array<string, mixed> */
    private function lesson(int $id): array
    {
        return $this->shape(DB::table('dialect_lessons')->where('id', $id)->first(['id', 'phrase', 'guidance', 'active', 'source', 'updated_at']));
    }

    /** @return array<string, mixed> */
    private function shape(object $row): array
    {
        return ['id' => (int) $row->id, 'phrase' => $row->phrase, 'guidance' => $row->guidance,
            'active' => (bool) $row->active, 'source' => $row->source, 'updated_at' => $row->updated_at];
    }

    /** @param array<string, mixed> $details */
    private function audit(string $event, array $details): void
    {
        DB::table('admin_audit_events')->insert([
            'user_id' => Auth::guard('web')->id(), 'event' => $event, 'details' => json_encode($details), 'created_at' => now(),
        ]);
    }

    /** @param array<string, mixed> $payload */
    private function noStore(array $payload, int $status = 200): JsonResponse
    {
        return response()->json($payload, $status)->header('Cache-Control', 'no-store');
    }
}
