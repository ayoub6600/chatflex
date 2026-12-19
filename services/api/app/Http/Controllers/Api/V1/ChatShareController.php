<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Sharing\ChatShares;
use App\Http\Controllers\Controller;
use App\Models\Conversation;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

/** «شارك الدردشة»: share a chat by link, open a shared chat, and continue it in your own account. */
class ChatShareController extends Controller
{
    public function store(Request $request, int $id, ChatShares $shares): JsonResponse
    {
        return response()->json(['data' => $shares->share($this->owned($request, $id))]);
    }

    public function destroy(Request $request, int $id, ChatShares $shares): JsonResponse
    {
        $shares->stop($this->owned($request, $id));

        return response()->json(null, 204);
    }

    /** The shared chat as the app shows it before continuing. Anyone with the link may read it. */
    public function show(string $token, ChatShares $shares): JsonResponse
    {
        $shared = $shares->open($token);
        abort_if($shared === null, 404, 'This link was stopped or does not exist.');

        return response()->json(['data' => ['title' => $shared['title'], 'messages' => $shared['messages']]])
            ->header('Cache-Control', 'no-store');
    }

    /** Continue a friend's chat: a copy of it becomes one of your own chats. */
    public function continue(Request $request, string $token, ChatShares $shares): JsonResponse
    {
        $copy = $shares->continueAs((int) $request->user()->id, $token);
        abort_if($copy === null, 404, 'This link was stopped or does not exist.');

        return response()->json(['data' => $copy]);
    }

    /** The page a shared link opens in any browser (WhatsApp, Messenger…). */
    public function page(string $token, ChatShares $shares): Response
    {
        $shared = $shares->open($token, count: true);

        return response()->view('shared.chat', ['shared' => $shared, 'token' => $token, 'url' => ChatShares::url($token)], $shared === null ? 404 : 200)
            ->header('Cache-Control', 'no-store')->header('X-Robots-Tag', 'noindex, nofollow')
            ->header('Referrer-Policy', 'no-referrer');
    }

    private function owned(Request $request, int $id): Conversation
    {
        return Conversation::where('user_id', $request->user()->id)->whereNull('hidden_at')->findOrFail($id);
    }
}
