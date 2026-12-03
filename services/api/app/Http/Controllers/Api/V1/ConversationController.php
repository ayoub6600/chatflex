<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Billing\Wallet;
use App\Domains\Teaching\DialectTeacher;
use App\Http\Controllers\Controller;
use App\Models\Conversation;
use Illuminate\Database\QueryException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class ConversationController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate(['q' => ['sometimes', 'nullable', 'string', 'max:120']]);
        $query = trim($data['q'] ?? '');
        $conversations = Conversation::where('user_id', $request->user()->id);
        if ($query !== '') {
            $pattern = '%'.str_replace(['!', '%', '_'], ['!!', '!%', '!_'], $query).'%';
            $conversations->where(function ($builder) use ($pattern) {
                $builder->whereRaw("title LIKE ? ESCAPE '!'", [$pattern])
                    ->orWhereHas('messages', fn ($messages) => $messages->whereRaw("content LIKE ? ESCAPE '!'", [$pattern]));
            });
        }

        return response()->json(['data' => $conversations
            ->orderByDesc('updated_at')->orderByDesc('id')->limit(100)->get(['id', 'title', 'updated_at'])]);
    }

    public function store(Request $request): JsonResponse
    {
        $data = $request->validate(['title' => ['required', 'string', 'max:120'], 'request_key' => ['required', 'uuid']]);
        $data['request_key'] = strtolower($data['request_key']);
        $conversation = new Conversation(['title' => $data['title']]);
        $conversation->user_id = $request->user()->id;
        $conversation->client_request_key = $data['request_key'];
        try {
            $conversation->save();
        } catch (QueryException $e) {
            $existing = Conversation::where('user_id', $request->user()->id)->where('client_request_key', $data['request_key'])->first();
            if (! $existing) {
                throw $e;
            }
            if ($existing->title !== $data['title']) {
                return response()->json(['message' => 'Request key already used for another title.'], 409);
            }

            return response()->json(['data' => $existing->only(['id', 'title', 'updated_at'])]);
        }

        return response()->json(['data' => $conversation->only(['id', 'title', 'updated_at'])], 201);
    }

    public function show(Request $request, int $id): JsonResponse
    {
        $conversation = $this->owned($request, $id);

        return response()->json(['data' => ['id' => $conversation->id, 'title' => $conversation->title,
            'messages' => $conversation->messages()->orderBy('id')->get(['id', 'role', 'content', 'created_at'])]]);
    }

    public function message(Request $request, int $id, AiProvider $provider, AiRuntime $runtime, DialectTeacher $teacher, Wallet $wallet): JsonResponse
    {
        $conversation = $this->owned($request, $id);
        $data = $request->validate(['content' => ['required', 'string', 'max:2000'], 'request_key' => ['required', 'uuid'], 'mode' => ['sometimes', 'in:text,voice']]);
        $data['request_key'] = strtolower($data['request_key']);
        $hash = hash('sha256', $data['content']);
        try {
            $operationId = DB::transaction(function () use ($conversation, $data, $hash, $runtime, $provider, $request, $wallet) {
                $id = DB::table('conversation_requests')->insertGetId([
                    'conversation_id' => $conversation->id, 'request_key' => $data['request_key'],
                    'content_hash' => $hash, 'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
                ]);
                $runtime->admit($request->user()->id, $provider->id());
                $wallet->reserve($request->user()->id, $id);

                return $id;
            });
        } catch (AiAdmissionDenied $denied) {
            $reset = now('UTC')->startOfDay()->addDay();
            $payload = ['code' => $denied->reason];
            if ($denied->status === 429) {
                $payload['retry_at'] = $reset->toIso8601String();
            }
            $response = response()->json($payload, $denied->status)
                ->header('Cache-Control', 'no-store');

            return $denied->status === 429 ? $response->header('Retry-After', max(1, (int) ceil(now('UTC')->diffInSeconds($reset, absolute: true)))) : $response;
        } catch (QueryException $e) {
            $existing = DB::table('conversation_requests')->where('conversation_id', $conversation->id)->where('request_key', $data['request_key'])->first();
            if (! $existing) {
                throw $e;
            }
            if (! hash_equals($existing->content_hash, $hash)) {
                return response()->json(['message' => 'Request key already used for different content.'], 409);
            }
            if ($existing->status !== 'completed') {
                return response()->json(['message' => 'Request is not completed.', 'status' => $existing->status], 409);
            }
            $messages = $conversation->messages()->whereIn('id', [$existing->user_message_id, $existing->assistant_message_id])->orderBy('id')->get(['id', 'role', 'content', 'created_at']);
            if ($messages->count() !== 2) {
                return response()->json(['message' => 'Saved result unavailable.'], 409);
            }

            return response()->json(['data' => $messages, 'meta' => ['provider' => $existing->provider, 'live' => $existing->provider !== 'mock', 'replayed' => true]]);
        }

        try {
            $history = $conversation->messages()->latest('id')->limit(20)->get(['role', 'content'])->reverse()->values()->toArray();
            $lessons = $teacher->relevantLessons($data['content']);
            $result = $provider->respond(new AiRequest(message: $data['content'], context: [
                'messages' => $history, 'lessons' => $lessons, 'system' => $teacher->instructions($lessons).(($data['mode'] ?? 'text') === 'voice' ? self::VOICE_STYLE : ''),
            ]));
            $reply = $teacher->interpret($result->text);
            $input = $result->usage['input_tokens'] ?? null;
            $output = $result->usage['output_tokens'] ?? null;
            $measured = is_int($input) && $input >= 0 && is_int($output) && $output >= 0;
            $messages = DB::transaction(function () use ($conversation, $data, $result, $reply, $operationId, $provider, $input, $output, $measured) {
                $userMessage = $conversation->messages()->create(['role' => 'user', 'content' => $data['content']]);
                $assistantMessage = $conversation->messages()->create(['role' => 'assistant', 'content' => $reply['text']]);
                if ($reply['escalate']) {
                    DB::table('ai_escalations')->insert([
                        'conversation_id' => $conversation->id, 'user_message_id' => $userMessage->id,
                        'assistant_message_id' => $assistantMessage->id, 'question' => $data['content'],
                        'reason' => $reply['reason'], 'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
                    ]);
                }
                $conversation->touch();
                DB::table('conversation_requests')->where('id', $operationId)->update([
                    'status' => 'completed', 'provider' => $provider->id(), 'user_message_id' => $userMessage->id,
                    'assistant_message_id' => $assistantMessage->id, 'updated_at' => now(),
                    'input_tokens' => $measured ? $input : null, 'output_tokens' => $measured ? $output : null,
                    'model_id' => mb_substr($result->model, 0, 160),
                ]);

                return [$userMessage->only(['id', 'role', 'content', 'created_at']), $assistantMessage->only(['id', 'role', 'content', 'created_at'])];
            });
        } catch (\Throwable $e) {
            DB::table('conversation_requests')->where('id', $operationId)->where('status', 'pending')->update(['status' => 'failed', 'updated_at' => now()]);
            $wallet->refund($operationId);

            return response()->json(['message' => 'The assistant could not complete this request.', 'status' => 'failed'], 503);
        }

        return response()->json(['data' => $messages, 'meta' => ['provider' => $provider->id(), 'live' => $provider->id() !== 'mock', 'replayed' => false]], 201);
    }

    private const VOICE_STYLE = "\nهذي مكالمة صوتية: ردك بيتقرا بصوت عالي. رد بجملتين أو ثلاث قصار، بكلام طبيعي كأنك تحكي مع صاحبك بالليبي، "
        ."بدون قوائم أو رموز أو روابط أو إيموجي. خلي نبرتك تناسب إحساس الزبون: افرح معاه لو فرحان، وكون حنين لو زعلان. ولو يحتاج تفاصيل كثيرة، قوله إنك تقدر تكتبهاله في الدردشة.\n";

    private function owned(Request $request, int $id): Conversation
    {
        return Conversation::where('user_id', $request->user()->id)->findOrFail($id);
    }
}
