<?php

namespace App\Http\Controllers\Console;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** Subscriptions sold (cards, manual payments) and recharge card inventory. */
class SalesController extends ConsoleController
{
    public function subscriptions(Request $request): JsonResponse
    {
        $data = $request->validate(['source' => ['sometimes', 'nullable', 'in:all,card,manual,moamalat,lypay'], 'state' => ['sometimes', 'nullable', 'in:all,active,ended']]);
        $query = DB::table('subscriptions as s')->join('users as u', 'u.id', '=', 's.user_id')->join('plans as p', 'p.id', '=', 's.plan_id')
            ->orderByDesc('s.id')
            ->select(['s.id', 's.starts_at', 's.ends_at', 's.units_granted', 's.units_remaining', 's.price_minor', 's.source', 's.source_ref', 's.created_at',
                'u.id as user_id', 'u.email as user_email', 'p.name_ar', 'p.name_en']);
        if (filled($data['source'] ?? null) && $data['source'] !== 'all') {
            $query->where('s.source', $data['source']);
        }
        match ($data['state'] ?? 'all') {
            'active' => $query->where('s.ends_at', '>', now()),
            'ended' => $query->where('s.ends_at', '<=', now()),
            default => null,
        };
        $page = $this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'plan_name_ar' => $row->name_ar, 'plan_name_en' => $row->name_en,
            'user' => ['id' => (int) $row->user_id, 'email' => $row->user_email],
            'starts_at' => $this->iso($row->starts_at), 'ends_at' => $this->iso($row->ends_at), 'active' => now()->lt($row->ends_at),
            'units_granted' => (int) $row->units_granted, 'units_remaining' => (int) $row->units_remaining,
            'price_minor' => (int) $row->price_minor, 'source' => $row->source, 'source_ref' => $row->source_ref, 'created_at' => $this->iso($row->created_at),
        ]);
        $page['totals'] = [
            'month_minor' => (int) DB::table('subscriptions')->where('created_at', '>=', now()->startOfMonth())->sum('price_minor'),
            'month_count' => DB::table('subscriptions')->where('created_at', '>=', now()->startOfMonth())->count(),
            'all_minor' => (int) DB::table('subscriptions')->sum('price_minor'),
        ];

        return $this->json($page);
    }

    public function cards(Request $request): JsonResponse
    {
        $data = $request->validate([
            'batch' => ['sometimes', 'nullable', 'string', 'max:40'],
            'status' => ['sometimes', 'nullable', 'in:all,unused,redeemed,void'],
        ]);
        $query = DB::table('recharge_cards as c')->join('plans as p', 'p.id', '=', 'c.plan_id')->leftJoin('users as u', 'u.id', '=', 'c.redeemed_by')
            ->orderByDesc('c.id')
            ->select(['c.id', 'c.batch', 'c.code_last4', 'c.status', 'c.redeemed_at', 'c.created_at', 'p.name_ar', 'p.name_en', 'u.email as redeemed_email']);
        if (filled($data['batch'] ?? null)) {
            $query->where('c.batch', $data['batch']);
        }
        if (filled($data['status'] ?? null) && $data['status'] !== 'all') {
            $query->where('c.status', $data['status']);
        }
        $page = $this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'batch' => $row->batch, 'last4' => $row->code_last4, 'status' => $row->status,
            'plan_name_ar' => $row->name_ar, 'plan_name_en' => $row->name_en, 'redeemed_by' => $row->redeemed_email,
            'redeemed_at' => $this->iso($row->redeemed_at), 'created_at' => $this->iso($row->created_at),
        ], 50);
        $page['batches'] = DB::table('recharge_cards')->selectRaw("batch, COUNT(*) AS total, SUM(CASE WHEN status = 'unused' THEN 1 ELSE 0 END) AS unused")
            ->groupBy('batch')->orderByDesc(DB::raw('MAX(id)'))->limit(50)->get()
            ->map(fn ($row) => ['batch' => $row->batch, 'total' => (int) $row->total, 'unused' => (int) $row->unused])->all();

        return $this->json($page);
    }

    /** Voids an unused card (lost or leaked), so it can never be redeemed. */
    public function voidCard(int $id): JsonResponse
    {
        $updated = DB::transaction(function () use ($id) {
            $updated = DB::table('recharge_cards')->where('id', $id)->where('status', 'unused')->update(['status' => 'void', 'updated_at' => now()]);
            if ($updated === 1) {
                $this->audit('billing.card.voided', ['card_id' => $id]);
            }

            return $updated;
        });

        return $updated === 1 ? $this->json(['data' => ['id' => $id, 'status' => 'void']]) : $this->json(['code' => 'card_not_unused'], 422);
    }

    /** Voids every unused card left in a batch. */
    public function voidBatch(Request $request): JsonResponse
    {
        $data = $request->validate(['batch' => ['required', 'string', 'max:40']]);
        $count = DB::transaction(function () use ($data) {
            $count = DB::table('recharge_cards')->where('batch', $data['batch'])->where('status', 'unused')->update(['status' => 'void', 'updated_at' => now()]);
            $this->audit('billing.batch.voided', ['batch' => $data['batch'], 'count' => $count]);

            return $count;
        });

        return $this->json(['data' => ['voided' => $count]]);
    }
}
