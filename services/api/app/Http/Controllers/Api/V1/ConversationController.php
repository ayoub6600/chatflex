<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Http\Controllers\Controller;
use App\Models\Conversation;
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
        $data = $request->validate(['title' => ['required', 'string', 'max:120']]);
        $conversation = new Conversation(['title' => $data['title']]);
        $conversation->user_id = $request->user()->id;
        $conversation->save();

        return response()->json(['data' => $conversation->only(['id', 'title', 'updated_at'])], 201);
    }

    public function show(Request $request, int $id): JsonResponse
    {
        $conversation = $this->owned($request, $id);

        return response()->json(['data' => ['id' => $conversation->id, 'title' => $conversation->title,
            'messages' => $conversation->messages()->orderBy('id')->get(['id', 'role', 'content', 'created_at'])]]);
    }

    public function message(Request $request, int $id, AiProvider $provider): JsonResponse
    {
        $conversation = $this->owned($request, $id);
        $data = $request->validate(['content' => ['required', 'string', 'max:2000']]);
        $result = $provider->respond(new AiRequest(message: $data['content']));
        $messages = DB::transaction(function () use ($conversation, $data, $result) {
            $userMessage = $conversation->messages()->create(['role' => 'user', 'content' => $data['content']]);
            $assistantMessage = $conversation->messages()->create(['role' => 'assistant', 'content' => $result->text]);
            $conversation->touch();

            return [$userMessage->only(['id', 'role', 'content', 'created_at']), $assistantMessage->only(['id', 'role', 'content', 'created_at'])];
        });

        return response()->json(['data' => $messages, 'meta' => ['provider' => $provider->id(), 'live' => false]], 201);
    }

    private function owned(Request $request, int $id): Conversation
    {
        return Conversation::where('user_id', $request->user()->id)->findOrFail($id);
    }
}
