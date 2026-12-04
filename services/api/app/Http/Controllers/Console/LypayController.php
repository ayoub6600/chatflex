<?php

namespace App\Http\Controllers\Console;

use App\Domains\Billing\LypayTransfers;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\Response;

/** The owner reviews bank-transfer (LYPay) receipts: approve grants the plan once, reject needs a reason. */
class LypayController extends ConsoleController
{
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate(['status' => ['sometimes', 'nullable', 'in:all,sent,approved,rejected']]);
        $query = DB::table('lypay_requests as r')->join('users as u', 'u.id', '=', 'r.user_id')->join('plans as p', 'p.id', '=', 'r.plan_id')
            ->orderByRaw("CASE WHEN r.status = 'sent' THEN 0 ELSE 1 END")->orderByDesc('r.id')
            ->select(['r.*', 'u.email as user_email', 'p.name_ar', 'p.name_en']);
        if (filled($data['status'] ?? null) && $data['status'] !== 'all') {
            $query->where('r.status', $data['status']);
        }
        $page = $this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'reference' => $row->reference, 'status' => $row->status,
            'user' => ['id' => (int) $row->user_id, 'email' => $row->user_email],
            'plan_name_ar' => $row->name_ar, 'plan_name_en' => $row->name_en, 'amount_minor' => (int) $row->amount_minor,
            'duplicate_of' => $row->duplicate_of ? (int) $row->duplicate_of : null, 'reject_reason' => $row->reject_reason,
            'created_at' => $this->iso($row->created_at), 'reviewed_at' => $this->iso($row->reviewed_at),
        ]);
        $page['pending'] = DB::table('lypay_requests')->where('status', 'sent')->count();

        return $this->json($page);
    }

    /** The screenshot, only through the signed-in console; never a public URL. */
    public function receipt(int $id): Response
    {
        $row = DB::table('lypay_requests')->where('id', $id)->first();
        if (! $row || ! Storage::disk('local')->exists($row->receipt_path)) {
            abort(404);
        }

        return response(Storage::disk('local')->get($row->receipt_path), 200, [
            'Content-Type' => $row->receipt_mime, 'Cache-Control' => 'no-store, private', 'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    public function approve(int $id, LypayTransfers $transfers): JsonResponse
    {
        if (! $transfers->approve($id, (int) Auth::guard('web')->id())) {
            return $this->json(['code' => 'already_decided', 'message' => 'This request was already decided.'], 409);
        }
        $this->audit('billing.lypay.approved', ['request_id' => $id]);

        return $this->json(['data' => ['status' => 'approved']]);
    }

    public function reject(Request $request, int $id, LypayTransfers $transfers): JsonResponse
    {
        $data = $request->validate(['reason' => ['required', 'string', 'min:3', 'max:200']]);
        if (! $transfers->reject($id, (int) Auth::guard('web')->id(), $data['reason'])) {
            return $this->json(['code' => 'already_decided', 'message' => 'This request was already decided.'], 409);
        }
        $this->audit('billing.lypay.rejected', ['request_id' => $id]);

        return $this->json(['data' => ['status' => 'rejected']]);
    }

    public function settings(LypayTransfers $transfers): JsonResponse
    {
        return $this->json(['data' => $transfers->settings()]);
    }

    public function saveSettings(Request $request, LypayTransfers $transfers): JsonResponse
    {
        $data = $request->validate([
            'enabled' => ['required', 'boolean'],
            'bank_name' => ['nullable', 'string', 'max:80'],
            'account_name' => ['nullable', 'string', 'max:120'],
            'account_number' => ['nullable', 'string', 'max:60'],
            'iban' => ['nullable', 'string', 'max:60'],
            'note' => ['nullable', 'string', 'max:300'],
        ]);
        $settings = $transfers->saveSettings($data);
        $this->audit('billing.lypay.settings');

        return $this->json(['data' => $settings]);
    }
}
