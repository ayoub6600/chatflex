<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Billing\GiftCards;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

/**
 * «اصنع لي كروت» from the owner's chat: the choices the app shows, then the real cards
 * in the form the owner picked (print PDF, Excel, a designed gift PDF, or numbers the app
 * draws as a gift picture for WhatsApp). Owner account only.
 */
class OwnerCardsController extends Controller
{
    public function options(Request $request, GiftCards $cards): JsonResponse
    {
        abort_unless((bool) $request->user()->is_admin, 403);

        return response()->json(['data' => ['plans' => $cards->plans(), 'formats' => GiftCards::FORMATS, 'max' => GiftCards::MAX_COUNT]])
            ->header('Cache-Control', 'no-store');
    }

    public function store(Request $request, GiftCards $cards): JsonResponse
    {
        $owner = $request->user();
        abort_unless((bool) $owner->is_admin, 403);
        $data = $request->validate([
            'plan_id' => ['required', 'integer', Rule::exists('plans', 'id')->where('active', true)],
            'count' => ['required', 'integer', 'min:1', 'max:'.GiftCards::MAX_COUNT],
            'format' => ['required', 'string', Rule::in(GiftCards::FORMATS)],
            'to' => ['sometimes', 'nullable', 'string', 'max:60'],
        ]);
        $plan = DB::table('plans')->where('id', $data['plan_id'])->first();
        $batch = 'chat-'.now()->format('ymd-His');
        $codes = DB::transaction(function () use ($cards, $data, $batch, $owner) {
            $codes = $cards->issue((int) $data['plan_id'], (int) $data['count'], $batch, (int) $owner->id);
            DB::table('admin_audit_events')->insert([
                'user_id' => $owner->id, 'event' => 'billing.cards.generated',
                'details' => json_encode(['plan_id' => (int) $data['plan_id'], 'batch' => $batch, 'count' => (int) $data['count'], 'from' => 'chat', 'format' => $data['format']]),
                'created_at' => now(),
            ]);

            return $codes;
        });
        // The cards exist from here on; if the file fails the numbers are still returned to the owner.
        $file = rescue(fn () => $cards->file($data['format'], $plan, $codes, $batch, $data['to'] ?? null), null, report: true);

        return response()->json(['data' => [
            'batch' => $batch, 'codes' => $codes, 'format' => $data['format'],
            'plan' => ['id' => (int) $plan->id, 'name_ar' => $plan->name_ar, 'name_en' => $plan->name_en] + GiftCards::facts($plan)
                + ['voice_minutes' => (int) ($plan->voice_minutes ?? 0), 'image_count' => (int) ($plan->image_count ?? 0)],
            'file' => $file === null ? null : ['url' => GiftCards::url($file['name']), 'title' => $file['title']],
        ]], 201)->header('Cache-Control', 'no-store');
    }
}
