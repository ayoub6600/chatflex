<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Agent\AgentTasks;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** «مهامي»: the customer's background tasks, started from the app or from the chat. */
class AgentTaskController extends Controller
{
    public function index(Request $request, AgentTasks $tasks): JsonResponse
    {
        return response()->json(['data' => $tasks->list((int) $request->user()->id),
            'meta' => ['daily_limit' => AgentTasks::dailyLimit($request->user())]]);
    }

    public function store(Request $request, AgentTasks $tasks): JsonResponse
    {
        $data = $request->validate(['goal' => ['required', 'string', 'min:4', 'max:1200'], 'conversation_id' => ['nullable', 'integer']]);
        $conversationId = isset($data['conversation_id'])
            ? DB::table('conversations')->where('id', $data['conversation_id'])->where('user_id', $request->user()->id)->value('id')
            : null;
        $started = $tasks->start($request->user(), $data['goal'], $conversationId === null ? null : (int) $conversationId);
        if (! $started['ok']) {
            return response()->json(['code' => $started['code'], 'message' => 'Task not started.'], $started['code'] === 'daily_limit' ? 429 : 422);
        }

        return response()->json(['data' => AgentTasks::shape(DB::table('agent_tasks')->find($started['id']))], 201);
    }

    public function answer(Request $request, AgentTasks $tasks, int $id): JsonResponse
    {
        $data = $request->validate(['approve' => ['required', 'boolean']]);
        abort_unless($tasks->answer((int) $request->user()->id, $id, (bool) $data['approve']), 404);

        return response()->json(['data' => AgentTasks::shape(DB::table('agent_tasks')->find($id))]);
    }

    public function destroy(Request $request, AgentTasks $tasks, int $id): JsonResponse
    {
        abort_unless($tasks->cancel((int) $request->user()->id, $id) === 1, 404);

        return response()->json(['data' => AgentTasks::shape(DB::table('agent_tasks')->find($id))]);
    }
}
