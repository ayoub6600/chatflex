<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\AiRuntime;
use App\Http\Controllers\Controller;
use Carbon\CarbonInterface;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class UsageController extends Controller
{
    public function __invoke(Request $request, AiRuntime $runtime): JsonResponse
    {
        $start = now('UTC')->startOfWeek(CarbonInterface::MONDAY);
        $end = $start->copy()->addWeek();
        $query = DB::table('conversation_requests as r')
            ->join('conversations as c', 'c.id', '=', 'r.conversation_id')
            ->where('c.user_id', $request->user()->id)->where('r.status', 'completed')
            ->where('r.updated_at', '>=', $start)->where('r.updated_at', '<', $end);
        $totals = $query->selectRaw('COUNT(*) AS completed, COUNT(r.input_tokens) AS measured, SUM(r.input_tokens) AS input_total, SUM(r.output_tokens) AS output_total')->first();
        $measuredCount = (int) $totals->measured;

        return response()->json(['data' => [
            'period_start' => $start->toIso8601String(), 'period_end' => $end->toIso8601String(), 'timezone' => 'UTC',
            'completed_replies' => (int) $totals->completed, 'measured_replies' => $measuredCount,
            'input_tokens' => $measuredCount > 0 ? (int) $totals->input_total : null,
            'output_tokens' => $measuredCount > 0 ? (int) $totals->output_total : null,
            'plan_limit' => null,
            'daily_requests' => $runtime->accountUsage($request->user()->id),
        ]])->header('Cache-Control', 'no-store');
    }
}
