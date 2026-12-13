<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Inbox\MetaPages;
use App\Domains\Shop\ShopAssistant;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use RuntimeException;
use Throwable;

/** Messenger and Instagram DMs for a merchant's linked Facebook Page. */
class MetaInboxController extends Controller
{
    private const ERRORS = [
        'not_linked' => ['اربط صفحتك في فيسبوك من الإضافات أولاً.', 409],
        'no_messages' => ['ما فيش رسائل من الزبون هذا.', 422],
        'window_closed' => ['ما تقدرش تبعث للزبون هذا توا: الرد مسموح بس خلال 24 ساعة من آخر رسالة منه. لما يبعتلك من جديد تقدر ترد.', 422],
        'send_failed' => ['ميتا ما قبلتش الرسالة. جرّب بعد شوية.', 502],
    ];

    public function verify(Request $request): Response
    {
        $token = (string) config('chatflex.meta.verify_token');
        $ok = $token !== '' && $request->query('hub_mode') === 'subscribe' && hash_equals($token, (string) $request->query('hub_verify_token'));

        return $ok ? response((string) $request->query('hub_challenge'), 200, ['Content-Type' => 'text/plain']) : response('', 403);
    }

    public function receive(Request $request, MetaPages $pages): Response
    {
        if (! $pages->validSignature($request->getContent(), $request->header('X-Hub-Signature-256'))) {
            return response('', 401);
        }
        $pages->receive((array) $request->json()->all());

        return response('', 200);
    }

    public function conversations(Request $request, MetaPages $pages, string $channel): JsonResponse
    {
        return response()->json(['data' => app(ShopAssistant::class)->decorate($request->user()->id, $channel, $pages->conversations($request->user(), $channel))]);
    }

    public function messages(Request $request, MetaPages $pages, string $channel, string $customer): JsonResponse
    {
        $response = $this->guard(fn () => $pages->messages($request->user(), $channel, $customer));
        if ($response->isOk()) {
            $response->setData($response->getData(true) + ['open' => $pages->canReplyFree($request->user(), $channel, $customer)]
                + app(ShopAssistant::class)->state($request->user()->id, $channel, $customer));
        }

        return $response;
    }

    public function text(Request $request, MetaPages $pages, string $channel, string $customer): JsonResponse
    {
        $data = $request->validate(['text' => ['required', 'string', 'max:2000']]);

        return $this->guard(fn () => $pages->sendText($request->user(), $channel, $customer, $data['text']), 201);
    }

    public function suggest(Request $request, MetaPages $pages, string $channel, string $customer): JsonResponse
    {
        $data = $request->validate(['hint' => ['nullable', 'string', 'max:300']]);
        try {
            return $this->guard(fn () => ['text' => $pages->suggest($request->user(), $channel, $customer, $data['hint'] ?? null)]);
        } catch (AiAdmissionDenied $e) {
            return response()->json(['code' => $e->getMessage(), 'message' => 'خلصت رسائلك لليوم في شات فلكس. اشحن رصيدك ولا جرّب بكرة.'], 429);
        } catch (Throwable) {
            return response()->json(['code' => 'suggest_failed', 'message' => 'ما قدرناش نقترح رد توا. جرّب بعد شوية.'], 503);
        }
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
