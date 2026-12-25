<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Inbox\MetaPages;
use App\Domains\Links\LinkedApps;
use App\Domains\Plugins\Plugins;
use App\Domains\WhatsApp\WhatsAppBusiness;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use RuntimeException;

/** ChatFlex Link: the customer's own apps (docs/LINKED_APPS.md). */
class LinkController extends Controller
{
    public function index(Request $request, LinkedApps $links): JsonResponse
    {
        return response()->json(['data' => array_merge($links->overview($request->user()), app(Plugins::class)->overview($request->user()), [app(WhatsAppBusiness::class)->overview($request->user()), app(MetaPages::class)->overview($request->user())])]);
    }

    public function start(Request $request, LinkedApps $links, string $app): JsonResponse
    {
        if ($app === MetaPages::APP) {
            abort_unless(app(MetaPages::class)->available(), 404);

            return response()->json(['data' => app(MetaPages::class)->authorizeLinks($request->user())]);
        }
        if ($app === 'whatsapp') {
            abort_unless(app(WhatsAppBusiness::class)->coexistAvailable(), 404);

            return response()->json(['data' => app(WhatsAppBusiness::class)->startCoexist($request->user())]);
        }
        if (in_array($app, Plugins::PLUGINS, true)) {
            $plugins = app(Plugins::class);
            abort_unless($plugins->available($app), 404);

            return response()->json(['data' => $plugins->authorizeLinks($request->user(), $app)]);
        }
        abort_unless($links->available($app), 404);

        return response()->json(['data' => $links->authorizeLinks($request->user(), $app)]);
    }

    /** The partner app sends the browser back here with a one-time code. */
    public function callback(Request $request, LinkedApps $links, string $app): Response
    {
        $plugin = in_array($app, Plugins::PLUGINS, true);
        $meta = $app === MetaPages::APP;
        abort_unless($meta ? app(MetaPages::class)->available() : ($plugin ? app(Plugins::class)->available($app) : $links->available($app)), 404);
        $code = $request->query('code');
        $state = $request->query('state');
        $ok = false;
        if (is_string($code) && is_string($state) && $request->query('error') === null && strlen($code) <= 200 && strlen($state) <= 2000) {
            try {
                match (true) {
                    $meta => app(MetaPages::class)->complete($code, $state),
                    $plugin => app(Plugins::class)->complete($app, $code, $state),
                    default => $links->complete($app, $code, $state),
                };
                $ok = true;
            } catch (RuntimeException) {
                $ok = false;
            }
        }
        $title = $ok ? 'تم الربط ✅' : 'ما تمش الربط';
        $body = $ok ? 'حسابك في '.($meta ? MetaPages::NAME : ($plugin ? Plugins::NAMES[$app] : LinkedApps::NAMES[$app])).' مربوط بشات فلكس. ارجع لشات فلكس وكمّل.' : 'صار مشكل ولا رفضت الربط. ارجع لشات فلكس وجرّب مرة ثانية.';

        return response('<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
            .'<title>'.e($title).'</title><style>body{font-family:system-ui,sans-serif;background:#16130f;color:#f6efe4;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0;padding:24px;text-align:center}h1{font-size:28px}p{font-size:18px;opacity:.85}</style></head>'
            .'<body><main><h1>'.e($title).'</h1><p>'.e($body).'</p></main></body></html>', $ok ? 200 : 400, ['Content-Type' => 'text/html; charset=utf-8']);
    }

    public function destroy(Request $request, LinkedApps $links, string $app): JsonResponse
    {
        if ($app === MetaPages::APP) {
            app(MetaPages::class)->unlink($request->user());

            return response()->json(['data' => ['app' => $app, 'status' => 'unlinked']]);
        }
        if ($app === 'whatsapp') {
            app(WhatsAppBusiness::class)->unlink($request->user());

            return response()->json(['data' => ['app' => $app, 'status' => 'unlinked']]);
        }
        if (in_array($app, Plugins::PLUGINS, true)) {
            app(Plugins::class)->unlink($request->user(), $app);

            return response()->json(['data' => ['app' => $app, 'status' => 'unlinked']]);
        }
        abort_unless(in_array($app, LinkedApps::APPS, true), 404);
        $links->unlink($request->user(), $app);

        return response()->json(['data' => ['app' => $app, 'status' => 'unlinked']]);
    }

    /** The customer tapped «تأكيد» on an offer card: only now is the order placed. */
    public function confirm(Request $request, LinkedApps $links, int $quote): JsonResponse
    {
        $order = $links->confirm($request->user(), $quote);
        if ($order === null) {
            return response()->json(['code' => 'quote_unavailable', 'message' => 'This offer expired or the app refused it.', 'message_ar' => $links->lastError], 422);
        }

        return response()->json(['data' => $order]);
    }

    /** «وين وصل طلبي؟» on the card: the order's status from the partner app. */
    public function track(Request $request, LinkedApps $links, int $quote): JsonResponse
    {
        $order = $links->track($request->user(), $quote);
        abort_if($order === null, 404);

        return response()->json(['data' => $order]);
    }

    /** «إلغاء الطلب» on the card, while the partner app still allows it. */
    public function cancel(Request $request, LinkedApps $links, int $quote): JsonResponse
    {
        $order = $links->cancel($request->user(), $quote);
        if ($order === null) {
            return response()->json(['code' => 'cancel_refused', 'message' => 'The app did not cancel this order.', 'message_ar' => $links->lastError], 422);
        }

        return response()->json(['data' => $order]);
    }

    /** The customer picked another ride type on the card: same trip, new price. */
    public function requote(Request $request, LinkedApps $links, int $quote): JsonResponse
    {
        $data = $request->validate(['ride_type' => ['required', 'string', 'max:40']]);
        $fresh = $links->requote($request->user(), $quote, $data['ride_type']);
        if ($fresh === null) {
            return response()->json(['code' => 'quote_unavailable', 'message' => 'The app could not price this ride type.', 'message_ar' => $links->lastError], 422);
        }

        return response()->json(['data' => $fresh]);
    }

    /** The customer shared their location for a waiting card: the price card takes its place. */
    public function locate(Request $request, LinkedApps $links, int $quote): JsonResponse
    {
        if (! $links->located($request->user())) {
            return response()->json(['code' => 'location_missing', 'message' => 'The location has not arrived yet.'], 409);
        }
        $fresh = $links->locate($request->user(), $quote);
        if ($fresh === null) {
            return response()->json(['code' => 'quote_unavailable', 'message' => 'The app could not prepare this order.', 'message_ar' => $links->lastError], 422);
        }

        return response()->json(['data' => $fresh]);
    }

    /** «تبي نحفظوا المكان هذا؟» → yes: saved in the app's own favorites. */
    public function savePlace(Request $request, LinkedApps $links, string $app): JsonResponse
    {
        abort_unless($links->available($app), 404);
        $data = $request->validate([
            'name' => ['required', 'string', 'max:40'], 'text' => ['required', 'string', 'max:120'],
            'lat' => ['required', 'numeric', 'between:-90,90'], 'lng' => ['required', 'numeric', 'between:-180,180'],
        ]);
        if (! $links->savePlace($request->user(), $app, ['name' => trim($data['name']), 'text' => $data['text'], 'lat' => (float) $data['lat'], 'lng' => (float) $data['lng']])) {
            return response()->json(['code' => 'place_not_saved', 'message' => 'The app did not save this place.', 'message_ar' => $links->lastError], 422);
        }

        return response()->json(['data' => ['saved' => true]], 201);
    }
}
