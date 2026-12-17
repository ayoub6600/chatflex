<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>اربط واتساب بزنس — ChatFlex</title>
<style>
  :root { color-scheme: light dark; --bg: #faf6ef; --fg: #1d1915; --muted: #6b6259; --accent: #e8743b; --ok: #1f8f4e; --bad: #c0392b; }
  @media (prefers-color-scheme: dark) { :root { --bg: #16130f; --fg: #f6efe4; --muted: #b6aa9b; } }
  body { margin: 0; background: var(--bg); color: var(--fg); font: 17px/1.75 system-ui, -apple-system, "Segoe UI", Tahoma, sans-serif; }
  main { max-width: 560px; margin: 0 auto; padding: 32px 18px 64px; }
  h1 { font-size: 26px; margin: 0 0 8px; }
  ol { padding-inline-start: 22px; } li { margin-bottom: 6px; }
  .muted { color: var(--muted); font-size: 15px; }
  button { width: 100%; border: 0; border-radius: 14px; padding: 16px; font: inherit; font-weight: 700; background: #1877f2; color: #fff; cursor: pointer; margin-top: 12px; }
  button:disabled { opacity: .6; cursor: default; }
  #status { margin-top: 18px; font-weight: 600; min-height: 1.75em; }
  #status.ok { color: var(--ok); } #status.bad { color: var(--bad); }
</style>
</head>
<body><main>
@if (! $valid)
  <h1>الرابط هذا انتهى</h1>
  <p>ارجع لشات فلكس ← الإضافات ← واتساب، وافتح الربط من جديد.</p>
@else
  <h1>خلّي رقمك يخدم في الزوز</h1>
  <p>رقمك يقعد شغال في تطبيق واتساب بزنس زي ما هو، ومساعد المحل في شات فلكس يرد على الزباين معاك.</p>
  <ol>
    <li>اضغط الزر تحت وادخل بحساب فيسبوك متاعك.</li>
    <li>اختار «اربط تطبيق واتساب بزنس» (Connect your existing WhatsApp Business App) وحط رقمك.</li>
    <li>ميتا تبعتلك رسالة في تطبيق واتساب بزنس: افتحها وامسح الكود (QR) ولا وافق.</li>
    <li>وافق على مشاركة المحادثات القديمة لو تبيها تبان في شات فلكس.</li>
  </ol>
  <p class="muted">لازم تكون مستعمل واتساب بزنس على الرقم هذا (نسخة حديثة). ما تمسحش التطبيق، وافتحه مرة على الأقل كل 14 يوم باش يقعد الربط شغال.</p>
  <button id="go" type="button" disabled>جاري التحميل…</button>
  <p id="status" role="status" aria-live="polite"></p>
  <script>
    (function () {
      var state = @json($state), configId = @json($configId);
      var code = null, session = null, sent = false;
      var go = document.getElementById('go'), status = document.getElementById('status');
      function say(text, kind) { status.textContent = text; status.className = kind || ''; }

      window.fbAsyncInit = function () {
        FB.init({ appId: @json($appId), autoLogAppEvents: true, xfbml: false, version: @json($version) });
        go.disabled = false; go.textContent = 'اربط بفيسبوك';
      };

      window.addEventListener('message', function (event) {
        if (!/(^|\.)facebook\.com$/.test(new URL(event.origin).hostname)) return;
        var data; try { data = typeof event.data === 'string' ? JSON.parse(event.data) : event.data; } catch (e) { return; }
        if (!data || data.type !== 'WA_EMBEDDED_SIGNUP') return;
        if (data.event === 'CANCEL') { say('وقفت قبل ما يكمل الربط. اضغط الزر وعاود.', 'bad'); go.disabled = false; return; }
        if (data.event === 'ERROR') { say('ميتا رجعت خطأ. عاود بعد شوية.', 'bad'); go.disabled = false; return; }
        if (String(data.event || '').indexOf('FINISH') === 0) { session = data.data || {}; finish(); }
      });

      function finish() {
        if (sent || !code || !session) return;
        sent = true; say('جاري الربط…');
        fetch('/api/v1/whatsapp/connect', {
          method: 'POST', headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
          body: JSON.stringify({ state: state, code: code, waba_id: session.waba_id || null, phone_number_id: session.phone_number_id || null })
        }).then(function (r) { return r.json().then(function (j) { return { ok: r.ok, body: j }; }); })
          .then(function (res) {
            if (res.ok) { go.hidden = true; say('تم الربط ✅ رقمك يخدم توا في واتساب بزنس وفي شات فلكس. ارجع لشات فلكس.', 'ok'); }
            else { sent = false; go.disabled = false; say((res.body && res.body.message) || 'ما تمش الربط. عاود مرة ثانية.', 'bad'); }
          })
          .catch(function () { sent = false; go.disabled = false; say('النت قطع. عاود مرة ثانية.', 'bad'); });
      }

      go.addEventListener('click', function () {
        go.disabled = true; say('كمّل في نافذة فيسبوك…');
        FB.login(function (response) {
          if (response.authResponse && response.authResponse.code) {
            code = response.authResponse.code;
            // Meta's message with the IDs can arrive a moment after the login reply.
            setTimeout(function () { if (!session) { session = {}; } finish(); }, 4000);
            finish();
          } else { go.disabled = false; say('ما تمش الدخول بفيسبوك. عاود.', 'bad'); }
        }, { config_id: configId, response_type: 'code', override_default_response_type: true,
             extras: { setup: {}, featureType: 'whatsapp_business_app_onboarding', sessionInfoVersion: '3' } });
      });
    })();
  </script>
  <script async defer crossorigin="anonymous" src="https://connect.facebook.net/en_US/sdk.js"></script>
@endif
</main></body>
</html>
