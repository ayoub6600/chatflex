<?php

namespace App\Domains\Expenses;

use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * «مصاريفي»: a customer's month in dinars: where the money went, how it stands against the
 * monthly budget, how much is left for each remaining day, and a budget suggested from past months.
 * No AI here, so opening the page costs nothing.
 */
final class ExpenseBook
{
    public const CATEGORIES = ['food', 'restaurant', 'transport', 'bills', 'health', 'home', 'clothes', 'education', 'fun', 'other'];

    public const TIMEZONE = 'Africa/Tripoli';

    /** @return array<string, mixed> */
    public function month(int $userId, ?string $month = null): array
    {
        $now = now(self::TIMEZONE);
        $start = $month !== null && preg_match('/^\d{4}-(0[1-9]|1[0-2])$/', $month) === 1
            ? Carbon::createFromFormat('!Y-m', $month, self::TIMEZONE)->startOfMonth()
            : $now->copy()->startOfMonth();
        $end = $start->copy()->endOfMonth();
        $rows = DB::table('expenses')->where('user_id', $userId)
            ->whereBetween('spent_on', [$start->toDateString(), $end->toDateString()])
            ->orderByDesc('spent_on')->orderByDesc('id')->get();

        $total = (int) $rows->sum('amount_milli');
        $byCategory = [];
        foreach ($rows as $row) {
            $byCategory[$row->category] = ($byCategory[$row->category] ?? 0) + (int) $row->amount_milli;
        }
        arsort($byCategory);
        $days = array_fill(1, $start->daysInMonth, 0);
        foreach ($rows as $row) {
            $days[(int) substr((string) $row->spent_on, 8, 2)] += (int) $row->amount_milli;
        }

        $budget = DB::table('expense_budgets')->where('user_id', $userId)->value('monthly_milli');
        $budget = $budget === null ? null : (int) $budget;
        $current = $start->isSameMonth($now);
        $daysLeft = $current ? $start->daysInMonth - $now->day + 1 : 0;
        $elapsed = $current ? $now->day : $start->daysInMonth;
        $projected = $current && $now->day >= 3 ? intdiv($total * $start->daysInMonth, max(1, $elapsed)) : null;

        return [
            'month' => $start->format('Y-m'),
            'is_current' => $current,
            'total_milli' => $total,
            'count' => $rows->count(),
            'budget_milli' => $budget,
            'left_milli' => $budget === null ? null : $budget - $total,
            'per_day_left_milli' => $budget !== null && $current && $budget > $total ? intdiv($budget - $total, max(1, $daysLeft)) : null,
            'projected_milli' => $projected,
            'status' => self::status($total, $budget, $projected),
            'suggested_budget_milli' => $this->suggestedBudget($userId, $start),
            'previous_total_milli' => (int) DB::table('expenses')->where('user_id', $userId)
                ->whereBetween('spent_on', [$start->copy()->subMonthNoOverflow()->startOfMonth()->toDateString(), $start->copy()->subMonthNoOverflow()->endOfMonth()->toDateString()])
                ->sum('amount_milli'),
            'categories' => array_map(fn ($code, $sum) => [
                'code' => $code, 'total_milli' => $sum, 'percent' => $total > 0 ? (int) round($sum * 100 / $total) : 0,
            ], array_keys($byCategory), array_values($byCategory)),
            'days' => array_values($days),
            'expenses' => $rows->map(fn ($row) => self::shape($row))->values()->all(),
        ];
    }

    /** ok, watch (on track to pass the budget), over (already passed), or none (no budget yet). */
    public static function status(int $total, ?int $budget, ?int $projected): string
    {
        if ($budget === null || $budget <= 0) {
            return 'none';
        }
        if ($total > $budget) {
            return 'over';
        }

        return $total * 100 >= $budget * 85 || ($projected !== null && $projected > $budget) ? 'watch' : 'ok';
    }

    /**
     * What the customer usually spends: the average of up to three earlier months that have expenses,
     * rounded up to 10 dinars. Null until there is a full month to learn from.
     */
    public function suggestedBudget(int $userId, Carbon $month): ?int
    {
        $totals = [];
        for ($i = 1; $i <= 3; $i++) {
            $m = $month->copy()->subMonthsNoOverflow($i);
            $sum = (int) DB::table('expenses')->where('user_id', $userId)
                ->whereBetween('spent_on', [$m->copy()->startOfMonth()->toDateString(), $m->copy()->endOfMonth()->toDateString()])
                ->sum('amount_milli');
            if ($sum > 0) {
                $totals[] = $sum;
            }
        }
        if ($totals === []) {
            return null;
        }
        $average = intdiv(array_sum($totals), count($totals));

        return (int) ceil($average / 10_000) * 10_000;
    }

    /** @return array<string, mixed> */
    public static function shape(object $row): array
    {
        return [
            'id' => (int) $row->id,
            'spent_on' => (string) $row->spent_on,
            'merchant' => $row->merchant,
            'category' => $row->category,
            'amount_milli' => (int) $row->amount_milli,
            'original_milli' => $row->original_milli === null ? null : (int) $row->original_milli,
            'original_currency' => $row->original_currency,
            'items' => $row->items ? (json_decode((string) $row->items, true) ?: []) : [],
            'note' => $row->note,
            'source' => $row->source,
        ];
    }
}
