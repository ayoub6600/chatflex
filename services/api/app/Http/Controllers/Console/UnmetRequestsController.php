<?php

namespace App\Http\Controllers\Console;

use App\Domains\Teaching\UnmetRequests;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;

/**
 * «طلبات ما تنفذتش»: what customers asked for that the assistant could not do, grouped by kind,
 * so the owner can teach it the best way and have it come back to each customer.
 */
class UnmetRequestsController extends ConsoleController
{
    private const EXAMPLES = 5;

    public function index(Request $request): JsonResponse
    {
        $data = $request->validate(['status' => ['sometimes', 'nullable', 'in:open,solved,dismissed']]);
        $status = $data['status'] ?? 'open';
        $groups = DB::table('unmet_requests')->where('status', $status)
            ->selectRaw('category_key, COUNT(*) as total, COUNT(DISTINCT user_id) as customers, MAX(id) as last_id, MAX(created_at) as last_at, MIN(created_at) as first_at')
            ->groupBy('category_key')->orderByDesc('total')->orderByDesc('last_id');
        $page = $this->paginate($groups, $request, function ($group) use ($status) {
            $rows = DB::table('unmet_requests')->where('status', $status)->where('category_key', $group->category_key)
                ->orderByDesc('id')->limit(self::EXAMPLES)->get();
            $latest = $rows->first();

            return [
                'key' => $group->category_key, 'category' => $latest?->category ?? $group->category_key,
                'count' => (int) $group->total, 'customers' => (int) $group->customers,
                'first_at' => $this->iso($group->first_at), 'last_at' => $this->iso($group->last_at),
                'examples' => $rows->map(fn ($row) => [
                    'id' => (int) $row->id, 'request' => $row->request, 'need' => $row->need,
                    'user_id' => $row->user_id === null ? null : (int) $row->user_id,
                    'conversation_id' => $row->conversation_id === null ? null : (int) $row->conversation_id,
                    'retry_status' => $row->retry_status, 'created_at' => $this->iso($row->created_at),
                ])->values()->all(),
            ];
        }, 20);
        $page['summary'] = [
            'open' => DB::table('unmet_requests')->where('status', 'open')->count(),
            'kinds' => DB::table('unmet_requests')->where('status', 'open')->distinct()->count('category_key'),
            'today' => DB::table('unmet_requests')->where('created_at', '>=', now()->subDay())->count(),
            'answered_again' => DB::table('unmet_requests')->where('retry_status', 'sent')->count(),
        ];

        return $this->json($page);
    }

    /** The owner wrote how to handle this kind of request: kept for every chat, and sent back to the customers waiting. */
    public function solve(Request $request, UnmetRequests $unmet): JsonResponse
    {
        $data = $request->validate([
            'key' => ['required', 'string', 'max:80'],
            'how' => ['required', 'string', 'min:3', 'max:1800'],
            'answer_customers' => ['sometimes', 'boolean'],
        ]);
        abort_unless(DB::table('unmet_requests')->where('category_key', $data['key'])->where('status', 'open')->exists(), 404);
        $result = $unmet->solve($data['key'], $data['how'], Auth::guard('web')->id(), (bool) ($data['answer_customers'] ?? true));
        $this->audit('unmet.solved', ['key' => $data['key']] + $result);

        return $this->json(['data' => $result]);
    }

    /** Not something ChatFlex will do: out of the list, the assistant keeps saying it politely. */
    public function dismiss(Request $request): JsonResponse
    {
        $data = $request->validate(['key' => ['required', 'string', 'max:80']]);
        $count = DB::table('unmet_requests')->where('category_key', $data['key'])->where('status', 'open')
            ->update(['status' => 'dismissed', 'updated_at' => now()]);
        abort_if($count === 0, 404);
        $this->audit('unmet.dismissed', ['key' => $data['key'], 'count' => $count]);

        return $this->json(['data' => ['dismissed' => $count]]);
    }

    public function reopen(Request $request): JsonResponse
    {
        $data = $request->validate(['key' => ['required', 'string', 'max:80']]);
        $count = DB::table('unmet_requests')->where('category_key', $data['key'])->where('status', 'dismissed')
            ->update(['status' => 'open', 'updated_at' => now()]);
        abort_if($count === 0, 404);
        $this->audit('unmet.reopened', ['key' => $data['key'], 'count' => $count]);

        return $this->json(['data' => ['reopened' => $count]]);
    }
}
