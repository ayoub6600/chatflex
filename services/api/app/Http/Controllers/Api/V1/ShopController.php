<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Shop\ShopAssistant;
use App\Domains\Shop\ShopProfile;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use RuntimeException;
use Throwable;

/** «مساعد المحل»: the merchant teaches the assistant about their shop and switches auto-replies on. */
class ShopController extends Controller
{
    private const ERRORS = [
        'not_ready' => ['اكتب اسم المحل وشوية معلومات عنه (ولا ضيف منتج أو سؤال) قبل ما تشغّل الرد الآلي.', 422],
        'too_many' => ['وصلت للحد (300 منتج وسؤال). امسح القديم وضيف الجديد.', 422],
        'not_found' => ['مش لاقينه.', 404],
    ];

    public function show(Request $request, ShopProfile $shop): JsonResponse
    {
        return response()->json(['data' => $shop->show($request->user())]);
    }

    public function update(Request $request, ShopProfile $shop): JsonResponse
    {
        $data = $request->validate([
            'name' => ['sometimes', 'nullable', 'string', 'max:120'],
            'about' => ['sometimes', 'nullable', 'string', 'max:3000'],
            'hours' => ['sometimes', 'nullable', 'string', 'max:300'],
            'address' => ['sometimes', 'nullable', 'string', 'max:300'],
            'delivery' => ['sometimes', 'nullable', 'string', 'max:500'],
            'payment' => ['sometimes', 'nullable', 'string', 'max:300'],
            'notes' => ['sometimes', 'nullable', 'string', 'max:3000'],
            'greeting' => ['sometimes', 'nullable', 'string', 'max:300'],
            'auto_reply' => ['sometimes', 'boolean'],
            'listed' => ['sometimes', 'boolean'],
        ]);

        return $this->guard(fn () => $shop->save($request->user(), $data));
    }

    public function addItem(Request $request, ShopProfile $shop, string $kind): JsonResponse
    {
        return $this->guard(fn () => $shop->addItem($request->user(), $this->kind($kind), $this->itemData($request, $kind, true)), 201);
    }

    public function updateItem(Request $request, ShopProfile $shop, string $kind, int $id): JsonResponse
    {
        return $this->guard(fn () => $shop->updateItem($request->user(), $id, $this->itemData($request, $kind, false)));
    }

    public function deleteItem(Request $request, ShopProfile $shop, string $kind, int $id): JsonResponse
    {
        return $this->guard(fn () => $shop->deleteItem($request->user(), $id));
    }

    /** The merchant tries a customer question; the answer is shown, never sent. Counts as one chat message. */
    public function preview(Request $request, ShopAssistant $assistant): JsonResponse
    {
        $data = $request->validate(['message' => ['required', 'string', 'max:1000']]);
        $user = $request->user();
        try {
            $runtime = app(AiRuntime::class);
            DB::transaction(fn () => $runtime->admit($user->id, (string) $runtime->snapshot()['provider'], (bool) $user->is_admin));
            $name = (string) (DB::table('shop_profiles')->where('user_id', $user->id)->value('name') ?? '');
            $reply = $assistant->compose($user->id, $name, 'whatsapp', [['in' => true, 'text' => $data['message']]]);

            return response()->json(['data' => $reply]);
        } catch (AiAdmissionDenied $e) {
            return response()->json(['code' => $e->getMessage(), 'message' => 'خلصت رسائلك لليوم في شات فلكس. جرّب بكرة ولا اشحن رصيدك.'], 429);
        } catch (Throwable $e) {
            report($e);

            return response()->json(['code' => 'preview_failed', 'message' => 'ما قدرناش نجرّب توا. جرّب بعد شوية.'], 503);
        }
    }

    /** Switch the assistant on or off for one customer (e.g. after handling them by hand). */
    public function bot(Request $request, ShopAssistant $assistant, string $channel, string $customer): JsonResponse
    {
        $data = $request->validate(['on' => ['required', 'boolean']]);

        return response()->json(['data' => $assistant->setBot($request->user()->id, $channel, $customer, (bool) $data['on'])]);
    }

    private function kind(string $kind): string
    {
        return $kind === 'products' ? 'product' : 'faq';
    }

    /** @return array<string, mixed> */
    private function itemData(Request $request, string $kind, bool $create): array
    {
        $required = $create ? 'required' : 'sometimes';

        return $request->validate($kind === 'products' ? [
            'title' => [$required, 'string', 'min:1', 'max:200'],
            'body' => ['sometimes', 'nullable', 'string', 'max:2000'],
            'price' => ['sometimes', 'nullable', 'numeric', 'min:0', 'max:1000000'],
            'available' => ['sometimes', 'boolean'],
        ] : [
            'title' => [$required, 'string', 'min:2', 'max:200'],
            'body' => [$required, 'string', 'min:1', 'max:2000'],
            'available' => ['sometimes', 'boolean'],
        ]);
    }

    private function guard(callable $work, int $status = 200): JsonResponse
    {
        try {
            return response()->json(['data' => $work()], $status);
        } catch (RuntimeException $e) {
            $known = isset(self::ERRORS[$e->getMessage()]);
            if (! $known) {
                report($e);
            }
            [$message, $code] = self::ERRORS[$e->getMessage()] ?? ['صار مشكل. جرّب مرة ثانية.', 500];

            return response()->json(['code' => $known ? $e->getMessage() : 'failed', 'message' => $message], $code);
        }
    }
}
