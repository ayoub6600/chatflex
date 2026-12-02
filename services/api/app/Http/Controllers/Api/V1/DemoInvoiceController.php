<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use Illuminate\Database\QueryException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class DemoInvoiceController extends Controller
{
    public function store(Request $request): JsonResponse
    {
        abort_unless(app()->environment(['local', 'testing']), 404);
        $data = $request->validate([
            'image' => ['required', 'image', 'mimes:jpg,jpeg,png,webp', 'max:5120'],
            'prompt' => ['required', 'string', 'max:2000'],
            'request_key' => ['required', 'uuid'],
        ]);
        $imageHash = hash_file('sha256', $request->file('image')->getRealPath());
        $promptHash = hash('sha256', $data['prompt']);

        try {
            $operation = DB::transaction(function () use ($data, $imageHash, $promptHash) {
                DB::table('demo_wallets')->insertOrIgnore([
                    'id' => 1, 'balance' => 40, 'created_at' => now(), 'updated_at' => now(),
                ]);
                DB::table('demo_wallets')->where('id', 1)->lockForUpdate()->first();
                $existing = DB::table('demo_invoice_operations')->where('request_key', $data['request_key'])->first();
                if ($existing) {
                    abort_unless($existing->image_hash === $imageHash && $existing->prompt_hash === $promptHash, 409, 'Request key already used.');

                    return $existing;
                }
                $updated = DB::table('demo_wallets')->where('id', 1)->where('balance', '>=', 2)
                    ->decrement('balance', 2, ['updated_at' => now()]);
                abort_unless($updated === 1, 422, 'Insufficient demo units.');
                $balance = DB::table('demo_wallets')->where('id', 1)->value('balance');
                DB::table('demo_invoice_operations')->insert([
                    'request_key' => $data['request_key'], 'image_hash' => $imageHash,
                    'prompt_hash' => $promptHash, 'units' => 2, 'balance_after' => $balance,
                    'created_at' => now(), 'updated_at' => now(),
                ]);

                return DB::table('demo_invoice_operations')->where('request_key', $data['request_key'])->first();
            });
        } catch (QueryException $exception) {
            $operation = DB::table('demo_invoice_operations')->where('request_key', $data['request_key'])->first();
            if (! $operation) {
                throw $exception;
            }
            abort_unless($operation->image_hash === $imageHash && $operation->prompt_hash === $promptHash, 409, 'Request key already used.');
        }

        return response()->json(['data' => [
            'id' => $operation->id, 'units' => $operation->units,
            'balance_after' => $operation->balance_after,
            'result' => 'نتيجة تجريبية: تم استلام صورة الفاتورة. تحليل الصورة الفعلي غير متصل بعد.',
        ]]);
    }

    public function index(): JsonResponse
    {
        abort_unless(app()->environment(['local', 'testing']), 404);

        return response()->json(['data' => DB::table('demo_invoice_operations')
            ->select('id', 'units', 'balance_after', 'created_at')->orderByDesc('id')->limit(50)->get()]);
    }
}
