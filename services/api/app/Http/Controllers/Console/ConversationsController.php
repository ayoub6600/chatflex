<?php

namespace App\Http\Controllers\Console;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** Read-only view of customer conversations, so the owner can follow quality and answer problems. */
class ConversationsController extends ConsoleController
{
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate([
            'search' => ['sometimes', 'nullable', 'string', 'max:120'],
            'user_id' => ['sometimes', 'nullable', 'integer'],
        ]);
        $query = DB::table('conversations as c')->join('users as u', 'u.id', '=', 'c.user_id')->orderByDesc('c.updated_at')->orderByDesc('c.id')
            ->select(['c.id', 'c.title', 'c.created_at', 'c.updated_at', 'u.id as user_id', 'u.name as user_name', 'u.email as user_email'])
            ->selectSub(DB::table('messages')->whereColumn('conversation_id', 'c.id')->selectRaw('COUNT(*)'), 'messages_count')
            ->selectSub(DB::table('ai_escalations')->whereColumn('conversation_id', 'c.id')->where('status', 'pending')->selectRaw('COUNT(*)'), 'pending_escalations');
        if (filled($data['user_id'] ?? null)) {
            $query->where('c.user_id', $data['user_id']);
        }
        if (filled($data['search'] ?? null)) {
            $term = $this->like($data['search']);
            $query->where(fn ($q) => $q->where('c.title', 'like', $term)->orWhere('u.email', 'like', $term)->orWhere('u.name', 'like', $term));
        }

        return $this->json($this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'title' => $row->title, 'created_at' => $this->iso($row->created_at), 'updated_at' => $this->iso($row->updated_at),
            'user' => ['id' => (int) $row->user_id, 'name' => $row->user_name, 'email' => $row->user_email],
            'messages_count' => (int) $row->messages_count, 'pending_escalations' => (int) $row->pending_escalations,
        ]));
    }

    public function show(int $id): JsonResponse
    {
        $conversation = DB::table('conversations as c')->join('users as u', 'u.id', '=', 'c.user_id')->where('c.id', $id)
            ->first(['c.id', 'c.title', 'c.created_at', 'c.updated_at', 'u.id as user_id', 'u.name as user_name', 'u.email as user_email']);
        abort_unless($conversation, 404);
        $this->audit('conversation.viewed', ['conversation_id' => $id]);
        $providers = DB::table('conversation_requests')->where('conversation_id', $id)->whereNotNull('assistant_message_id')
            ->pluck('provider', 'assistant_message_id');

        return $this->json(['data' => [
            'id' => (int) $conversation->id, 'title' => $conversation->title,
            'created_at' => $this->iso($conversation->created_at), 'updated_at' => $this->iso($conversation->updated_at),
            'user' => ['id' => (int) $conversation->user_id, 'name' => $conversation->user_name, 'email' => $conversation->user_email],
            'messages' => DB::table('messages')->where('conversation_id', $id)->orderBy('id')->limit(500)->get(['id', 'role', 'content', 'created_at'])
                ->map(fn ($message) => [
                    'id' => (int) $message->id, 'role' => $message->role, 'content' => $message->content,
                    'created_at' => $this->iso($message->created_at), 'provider' => $providers[$message->id] ?? null,
                ])->all(),
        ]]);
    }
}
