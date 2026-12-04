<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\LypayTopup;
use App\Services\Payment\LypayException;
use App\Services\Payment\LypayReceiptStore;
use App\Services\Payment\LypayTopUpService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * «شحن LYPay» in Otlop Admin (admin.only + admin.ability:lypay.review; the company account: lypay.settings): the requests, the screenshot, one approval that
 * credits the customer's wallet once, a rejection with the reason the customer reads, and the company account.
 */
class LypayTopUpAdminController extends Controller
{
    private const STATUSES = ['open', 'sent', 'checking', 'approved', 'rejected', 'all'];

    public function __construct(private LypayTopUpService $topups, private LypayReceiptStore $receipts)
    {
    }

    public function index(Request $request): JsonResponse
    {
        $status = (string) $request->query('status', 'open');
        if (! in_array($status, self::STATUSES, true)) {
            return $this->fail(422, 'invalid_status', 'حالة غير معروفة.');
        }
        $q = LypayTopup::query()->with('user');
        if ($status === 'open') {
            $q->whereIn('status', LypayTopup::OPEN);
        } elseif ($status !== 'all') {
            $q->where('status', $status);
        }
        $search = trim((string) $request->query('q', ''));
        if ($search !== '') {
            $like = '%'.str_replace(['\\', '%', '_'], '', mb_substr($search, 0, 60)).'%';
            $q->where(function ($w) use ($like, $search) {
                $w->where('reference', 'like', strtoupper($like))
                    ->orWhere('ocr_reference', 'like', $like)
                    ->orWhereHas('user', function ($u) use ($like) {
                        $u->where('phone_number', 'like', $like)->orWhere('first_name', 'like', $like)->orWhere('last_name', 'like', $like);
                    });
                if (ctype_digit($search)) {
                    $w->orWhere('id', (int) $search);
                }
            });
        }
        // what is waiting: oldest first; what is decided: newest first
        in_array($status, ['open', 'sent', 'checking'], true) ? $q->orderBy('id') : $q->orderByDesc('id');
        $page = $q->paginate(20);

        return response()->json([
            'success' => true,
            'data' => collect($page->items())->map(fn (LypayTopup $r) => $this->topups->presentForAdmin($r))->all(),
            'meta' => ['current_page' => $page->currentPage(), 'last_page' => $page->lastPage(), 'total' => $page->total()],
            'counts' => ['open' => $this->topups->openCount()],
        ]);
    }

    /** For the Admin menu badge (polled, like admin/card-complaints/count). */
    public function count(): JsonResponse
    {
        return response()->json(['success' => true, 'open' => $this->topups->openCount(), 'overdue' => $this->topups->overdueCount()]);
    }

    public function show(int $id): JsonResponse
    {
        return $this->ok($this->topups->detail(LypayTopup::findOrFail($id)));
    }

    public function receipt(int $id)
    {
        $row = LypayTopup::findOrFail($id);
        if (! $this->receipts->exists((string) $row->receipt_path)) {
            return $this->fail(404, 'receipt_missing', 'صورة التحويل غير موجودة.');
        }

        return response($this->receipts->get($row->receipt_path), 200, [
            'Content-Type' => $row->receipt_mime ?: 'image/jpeg',
            'Content-Disposition' => 'inline; filename="'.$row->reference.'.'.($row->receipt_mime === 'image/heic' ? 'heic' : 'jpg').'"',
            'Cache-Control' => 'private, no-store',
            'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    public function open(Request $request, int $id): JsonResponse
    {
        $row = $this->topups->open(LypayTopup::findOrFail($id), $this->actor($request));

        return $this->ok($this->topups->presentForAdmin($row->load('user')));
    }

    public function approve(Request $request, int $id): JsonResponse
    {
        $row = LypayTopup::findOrFail($id);
        $amount = $request->input('amount');
        if ($amount !== null && $amount !== '' && (! is_numeric($amount) || (float) $amount <= 0 || abs(round((float) $amount, 2) - (float) $amount) > 0.000001)) {
            return $this->fail(422, 'invalid_amount', 'المبلغ غير صالح (رقم موجب، بحد أقصى رقمين بعد الفاصلة).');
        }
        $note = $request->input('note');
        if ($note !== null && (! is_string($note) || mb_strlen($note) > 500)) {
            return $this->fail(422, 'invalid_note', 'الملاحظة نص حتى 500 حرف.');
        }
        try {
            [$row, $already] = $this->topups->approve($row, $amount === null || $amount === '' ? null : (float) $amount, $note, $this->actor($request));
        } catch (LypayException $e) {
            return $e->reason === 'already_rejected'
                ? $this->fail(409, 'already_rejected', 'الطلب مرفوض من قبل، لا يمكن شحنه.')
                : $this->fail(422, 'invalid_amount', 'المبلغ غير صالح.');
        }

        return $this->ok($this->topups->presentForAdmin($row->load('user')), $already ? 'الطلب مشحون من قبل.' : 'تم شحن المحفظة.', ['already_approved' => $already]);
    }

    public function reject(Request $request, int $id): JsonResponse
    {
        $row = LypayTopup::findOrFail($id);
        $reason = $request->input('reason');
        if (! is_string($reason) || mb_strlen(trim($reason)) < 3 || mb_strlen(trim($reason)) > 200) {
            return $this->fail(422, 'invalid_reason', 'اكتب سبب الرفض الذي سيقرؤه الزبون (3 إلى 200 حرف).');
        }
        try {
            [$row, $already] = $this->topups->reject($row, $reason, $this->actor($request));
        } catch (LypayException $e) {
            return $this->fail(409, 'already_approved', 'الطلب مشحون من قبل، لا يمكن رفضه.');
        }

        return $this->ok($this->topups->presentForAdmin($row->load('user')), $already ? 'الطلب مرفوض من قبل.' : 'تم الرفض، ووصل السبب للزبون.', ['already_rejected' => $already]);
    }

    public function settings(): JsonResponse
    {
        return $this->ok($this->topups->settings() + ['available' => $this->topups->isOpen()]);
    }

    public function saveSettings(Request $request): JsonResponse
    {
        [$values, $errors] = $this->topups->normaliseSettings($request->all());
        if ($errors !== []) {
            return response()->json(['success' => false, 'reason' => 'invalid_settings', 'message' => collect($errors)->flatten()->first(),
                'errors' => $errors, 'status_code' => 422], 422);
        }
        $saved = $this->topups->saveSettings($values, $this->actor($request));

        return $this->ok($saved + ['available' => $this->topups->isOpen()], 'تم الحفظ.');
    }

    private function actor(Request $request): string
    {
        $u = $request->user();

        return 'admin:'.mb_substr((string) ($u->email ?? $u->id ?? '?'), 0, 110);
    }

    private function ok(array $data, string $message = 'success', array $extra = []): JsonResponse
    {
        return response()->json(['success' => true, 'message' => $message, 'data' => $data] + $extra);
    }

    private function fail(int $status, string $reason, string $message): JsonResponse
    {
        return response()->json(['success' => false, 'reason' => $reason, 'message' => $message, 'status_code' => $status], $status);
    }
}
