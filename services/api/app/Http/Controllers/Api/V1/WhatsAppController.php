<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Shop\ShopAssistant;
use App\Domains\WhatsApp\WhatsAppBusiness;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use RuntimeException;
use Throwable;

/** The merchant's own WhatsApp: Meta's webhook, and their customer conversations in the app. */
class WhatsAppController extends Controller
{
    private const ERRORS = [
        'not_linked' => ['اربط رقم واتساب متاعك من الإضافات أولاً.', 409],
        'not_available' => ['ربط واتساب مش متاح توا.', 404],
        'bad_phone' => ['الرقم مش صحيح.', 422],
        'already_linked' => ['رقمك مربوط من قبل.', 409],
        'add_failed' => ['ميتا ما قبلتش الرقم. تأكد إنه مش مستعمل في تطبيق واتساب، وإن الاسم يطابق نشاطك.', 422],
        'code_failed' => ['ما قدرناش نبعتلك الكود توا. جرّب بعد دقيقة.', 502],
        'bad_code' => ['الكود غلط ولا انتهى. اطلب كود جديد.', 422],
        'register_failed' => ['ما قدرناش نفعّل الرقم. جرّب مرة ثانية.', 502],
        'window_closed' => ['ما تقدرش تبعث للزبون هذا توا: الرد المجاني مسموح بس خلال 24 ساعة من آخر رسالة منه. لما يبعتلك من جديد تقدر ترد.', 422],
        'no_messages' => ['ما فيش رسائل من الزبون هذا باش نقترح رد.', 422],
        'upload_failed' => ['ما قدرناش نرفع التسجيل الصوتي. جرّب مرة ثانية.', 502],
        'no_balance' => ['رصيدك ما يكفيش لرسالة قالب. اشحن من المحفظة في شات فليكس وارجع ابعث.', 402],
        'bad_state' => ['الرابط انتهى. ارجع للتطبيق واضغط ربط من جديد.', 422],
        'token_failed' => ['ميتا ما كملتش الربط. جرّب مرة ثانية.', 502],
        'no_number' => ['ما لقيناش رقم واتساب بزنس في الحساب اللي اخترته.', 422],
        'subscribe_failed' => ['ما قدرناش نوصلو رسائل الرقم للمساعد. جرّب مرة ثانية.', 502],
        'send_failed' => ['واتساب ما قبلش الرسالة. جرّب بعد شوية.', 502],
    ];

    public function addNumber(Request $request, WhatsAppBusiness $whatsapp): JsonResponse
    {
        $data = $request->validate([
            'cc' => ['required', 'string', 'regex:/^\d{1,3}$/'], 'number' => ['required', 'string', 'regex:/^\d{6,12}$/'],
            'name' => ['required', 'string', 'min:3', 'max:60'], 'method' => ['nullable', 'in:SMS,VOICE'],
        ]);

        return $this->guard(fn () => $whatsapp->addNumber($request->user(), $data['cc'], $data['number'], $data['name'], $data['method'] ?? 'SMS'));
    }

    public function verifyNumber(Request $request, WhatsAppBusiness $whatsapp): JsonResponse
    {
        $data = $request->validate(['code' => ['required', 'string', 'regex:/^\d{6}$/']]);

        return $this->guard(fn () => $whatsapp->verifyNumber($request->user(), $data['code']));
    }

    /** A link to our page that opens Meta's signup for the shop's WhatsApp Business app number. */
    public function connectUrl(Request $request, WhatsAppBusiness $whatsapp): JsonResponse
    {
        return $this->guard(fn () => ['url' => $whatsapp->coexistUrl($request->user())]);
    }

    /** The page in the browser: Meta's Embedded Signup with the "keep using the app" option. */
    public function connectPage(Request $request, WhatsAppBusiness $whatsapp): Response
    {
        return response()->view('whatsapp.connect', [
            'state' => (string) $request->query('state', ''), 'ready' => $whatsapp->coexistAvailable(),
            'appId' => (string) config('chatflex.whatsapp.app_id'), 'configId' => (string) config('chatflex.whatsapp.signup_config_id'),
            'version' => (string) config('chatflex.whatsapp.graph_version', 'v21.0'),
        ]);
    }

    /** The page posts what Meta gave it; the state ties it to the ChatFlex account that asked. */
    public function connectComplete(Request $request, WhatsAppBusiness $whatsapp): JsonResponse
    {
        $data = $request->validate([
            'state' => ['required', 'string', 'max:2000'], 'code' => ['required', 'string', 'max:2000'],
            'waba_id' => ['required', 'string', 'regex:/^\d{5,40}$/'], 'phone_number_id' => ['nullable', 'string', 'regex:/^\d{5,40}$/'],
        ]);

        return $this->guard(function () use ($whatsapp, $data) {
            $whatsapp->completeCoexist($data['state'], $data['code'], $data['waba_id'], $data['phone_number_id'] ?? null);

            return ['linked' => true];
        });
    }

    /** Meta checks the webhook address once with the verify token. */
    public function verify(Request $request): Response
    {
        $token = (string) config('chatflex.whatsapp.verify_token');
        $ok = $token !== '' && $request->query('hub_mode') === 'subscribe' && hash_equals($token, (string) $request->query('hub_verify_token'));

        return $ok ? response((string) $request->query('hub_challenge'), 200, ['Content-Type' => 'text/plain']) : response('', 403);
    }

    public function receive(Request $request, WhatsAppBusiness $whatsapp): Response
    {
        if (! $whatsapp->validSignature($request->getContent(), $request->header('X-Hub-Signature-256'))) {
            return response('', 401);
        }
        $whatsapp->receive((array) $request->json()->all());

        return response('', 200);
    }

    public function conversations(Request $request, WhatsAppBusiness $whatsapp): JsonResponse
    {
        return response()->json(['data' => app(ShopAssistant::class)->decorate($request->user()->id, 'whatsapp', $whatsapp->conversations($request->user()))]);
    }

    public function messages(Request $request, WhatsAppBusiness $whatsapp, string $waId): JsonResponse
    {
        $response = $this->guard(fn () => $whatsapp->messages($request->user(), $waId));
        if ($response->isOk()) {
            $response->setData($response->getData(true) + ['open' => $whatsapp->canReplyFree($request->user(), $waId)]
                + app(ShopAssistant::class)->state($request->user()->id, 'whatsapp', $waId));
        }

        return $response;
    }

    public function text(Request $request, WhatsAppBusiness $whatsapp, string $waId): JsonResponse
    {
        $data = $request->validate(['text' => ['required', 'string', 'max:4096']]);

        return $this->guard(fn () => $whatsapp->sendText($request->user(), $waId, $data['text']), 201);
    }

    public function voice(Request $request, WhatsAppBusiness $whatsapp, string $waId): JsonResponse
    {
        $request->validate(['audio' => ['required', 'file', 'max:16000', 'mimetypes:audio/ogg,application/ogg,audio/opus,audio/mp4,audio/x-m4a,audio/aac,video/mp4']]);

        return $this->guard(fn () => $whatsapp->sendVoice($request->user(), $waId, $request->file('audio')), 201);
    }

    public function suggest(Request $request, WhatsAppBusiness $whatsapp, string $waId): JsonResponse
    {
        $data = $request->validate(['hint' => ['nullable', 'string', 'max:300']]);
        try {
            return $this->guard(fn () => ['text' => $whatsapp->suggest($request->user(), $waId, $data['hint'] ?? null)]);
        } catch (AiAdmissionDenied $e) {
            return response()->json(['code' => $e->getMessage(), 'message' => 'خلصت رسائلك لليوم في شات فلكس. اشحن رصيدك ولا جرّب بكرة.'], 429);
        } catch (Throwable) {
            return response()->json(['code' => 'suggest_failed', 'message' => 'ما قدرناش نقترح رد توا. جرّب بعد شوية.'], 503);
        }
    }

    public function template(Request $request, WhatsAppBusiness $whatsapp, string $waId): JsonResponse
    {
        $data = $request->validate([
            'template' => ['required', 'string', 'max:512', 'regex:/^[a-z0-9_]+$/'],
            'language' => ['sometimes', 'string', 'max:15', 'regex:/^[a-z]{2,3}(_[A-Z]{2})?$/'],
            'params' => ['sometimes', 'array', 'max:10'],
            'params.*' => ['string', 'max:1024'],
        ]);

        return $this->guard(fn () => $whatsapp->sendTemplate($request->user(), $waId, $data['template'], $data['language'] ?? 'ar', array_values($data['params'] ?? [])), 201);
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
