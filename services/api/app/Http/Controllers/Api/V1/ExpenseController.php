<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Expenses\ExpenseBook;
use App\Domains\Expenses\ReceiptReader;
use App\Domains\Study\StudyCoach;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;
use RuntimeException;
use Throwable;

/** «مصاريفي»: the customer's expenses in dinars, a receipt photo read into an expense, and the monthly budget. */
class ExpenseController extends Controller
{
    private const IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'];

    private const ERRORS = [
        'receipt_unreadable' => ['ما قدرناش نقرا المجموع من الصورة. صوّر الفاتورة كاملة وقريب وفي ضو باهي، ولا زيدها بإيدك.', 422],
        'photos_unavailable' => ['قراية الصور مش متاحة توا. زيد المصروف بإيدك.', 422],
        'image_invalid' => ['الصورة لازم تكون JPEG ولا PNG ولا WebP.', 422],
    ];

    public function index(Request $request, ExpenseBook $book): JsonResponse
    {
        $month = $request->query('month');

        return response()->json(['data' => $book->month($request->user()->id, is_string($month) ? $month : null)]);
    }

    /** One receipt photo becomes one saved expense. Costs one message, given back when it can't be read. */
    public function receipt(Request $request, ReceiptReader $reader): JsonResponse
    {
        $request->validate(['photo' => ['required', 'file', 'max:6144']]);
        $bytes = (string) file_get_contents($request->file('photo')->getRealPath());
        $mime = (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
        if (! in_array($mime, self::IMAGE_TYPES, true) || @getimagesizefromstring($bytes) === false) {
            return $this->error('image_invalid');
        }
        $user = $request->user();
        $coach = app(StudyCoach::class);
        try {
            $charge = $coach->charge($user, 'expense_receipt');
        } catch (AiAdmissionDenied $denied) {
            return response()->json(['code' => $denied->reason, 'upgrade' => in_array($denied->reason, ['account_daily_limit', 'plan_required'], true),
                'message' => 'خلصت رسائلك لليوم. زيد المصروف بإيدك ولا اشترك باش تكمّل بالتصوير.'], $denied->status);
        }
        try {
            $read = $reader->read(['mime' => $mime, 'bytes' => $bytes], $charge['paid'], (bool) $user->is_admin);
        } catch (Throwable $e) {
            $coach->refund($user, $charge, 'expense_receipt_failed');
            $known = $e instanceof RuntimeException && isset(self::ERRORS[$e->getMessage()]);
            if (! $known) {
                report($e);
            }

            return $this->error($known ? $e->getMessage() : 'receipt_unreadable');
        }
        $id = DB::table('expenses')->insertGetId([
            'user_id' => $user->id, 'spent_on' => $read['spent_on'], 'merchant' => $read['merchant'], 'category' => $read['category'],
            'amount_milli' => $read['amount_milli'], 'original_milli' => $read['original_milli'], 'original_currency' => $read['original_currency'],
            'items' => $read['items'] === [] ? null : json_encode($read['items'], JSON_UNESCAPED_UNICODE),
            'source' => 'receipt', 'created_at' => now(), 'updated_at' => now(),
        ]);

        return response()->json(['data' => ExpenseBook::shape(DB::table('expenses')->find($id))], 201);
    }

    public function store(Request $request): JsonResponse
    {
        $data = $this->validated($request, true);
        $id = DB::table('expenses')->insertGetId([
            'user_id' => $request->user()->id, 'spent_on' => $data['spent_on'] ?? now(ExpenseBook::TIMEZONE)->toDateString(),
            'merchant' => $data['merchant'] ?? null, 'category' => $data['category'], 'amount_milli' => $data['amount_milli'],
            'note' => $data['note'] ?? null, 'source' => 'manual', 'created_at' => now(), 'updated_at' => now(),
        ]);

        return response()->json(['data' => ExpenseBook::shape(DB::table('expenses')->find($id))], 201);
    }

    /** Fixes what the photo got wrong (amount, date, shop, category, note). */
    public function update(Request $request, int $id): JsonResponse
    {
        $row = DB::table('expenses')->where('user_id', $request->user()->id)->find($id) ?? abort(404);
        $data = $this->validated($request, false);
        $changes = array_intersect_key($data, array_flip(['spent_on', 'merchant', 'category', 'amount_milli', 'note']));
        if ($changes !== []) {
            DB::table('expenses')->where('id', $row->id)->update($changes + ['updated_at' => now()]);
        }

        return response()->json(['data' => ExpenseBook::shape(DB::table('expenses')->find($row->id))]);
    }

    public function destroy(Request $request, int $id): JsonResponse
    {
        DB::table('expenses')->where('user_id', $request->user()->id)->where('id', $id)->delete();

        return response()->json(null, 204);
    }

    /** Sets the monthly budget; an empty amount removes it. */
    public function budget(Request $request, ExpenseBook $book): JsonResponse
    {
        $data = $request->validate(['amount' => ['nullable', 'string', 'max:12']]);
        $userId = $request->user()->id;
        $typed = trim((string) ($data['amount'] ?? ''));
        if ($typed === '') {
            DB::table('expense_budgets')->where('user_id', $userId)->delete();
        } else {
            $milli = MarketController::parsePrice($typed);
            if ($milli === null || $milli < 1000) {
                throw ValidationException::withMessages(['amount' => 'invalid_amount']);
            }
            DB::table('expense_budgets')->updateOrInsert(['user_id' => $userId], ['monthly_milli' => $milli, 'created_at' => now(), 'updated_at' => now()]);
        }

        return response()->json(['data' => $book->month($userId)]);
    }

    /** @return array<string, mixed> */
    private function validated(Request $request, bool $creating): array
    {
        $required = $creating ? 'required' : 'sometimes';
        $data = $request->validate([
            'amount' => [$required, 'string', 'max:12'],
            'category' => [$required, Rule::in(ExpenseBook::CATEGORIES)],
            'merchant' => ['sometimes', 'nullable', 'string', 'max:120'],
            'note' => ['sometimes', 'nullable', 'string', 'max:300'],
            'spent_on' => ['sometimes', 'date_format:Y-m-d', 'before_or_equal:'.now(ExpenseBook::TIMEZONE)->addDay()->toDateString(), 'after:2020-01-01'],
        ]);
        if (array_key_exists('amount', $data)) {
            $milli = MarketController::parsePrice($data['amount']);
            if ($milli === null) {
                throw ValidationException::withMessages(['amount' => 'invalid_amount']);
            }
            $data['amount_milli'] = $milli;
        }

        return $data;
    }

    private function error(string $code): JsonResponse
    {
        [$message, $status] = self::ERRORS[$code];

        return response()->json(['code' => $code, 'message' => $message], $status);
    }
}
