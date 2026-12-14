@extends('legal.layout', ['title' => 'ربط واتساب بزنس'])
@section('content')
<h1>اربط رقم واتساب بزنس متاعك</h1>
<p>رقمك يبقى يخدم عادي في تطبيق واتساب بزنس على تلفونك، ومساعد المحل في شات فلكس يرد على الزبائن معاك.</p>
<ol class="muted">
  <li>لازم تطبيق واتساب بزنس محدّث (نسخة 2.24.17 ولا أحدث).</li>
  <li>اضغط الزر، ادخل بحساب فيسبوك، واختار «ربط تطبيق واتساب بزنس الحالي».</li>
  <li>ميتا تعطيك رمز QR: امسحه من التطبيق (الإعدادات ← الأجهزة المرتبطة) ووافق على مشاركة المحادثات.</li>
</ol>
@if (! $ready)
  <p><b>الربط هذا مش متاح توا. جرّب بعدين.</b></p>
@elseif ($state === '')
  <p><b>افتح الصفحة هذي من تطبيق شات فلكس (الإضافات ← واتساب).</b></p>
@else
  <p><button id="go" style="font:inherit;padding:12px 22px;border:0;border-radius:12px;background:var(--accent);color:#fff;cursor:pointer">ربط واتساب بزنس</button></p>
@endif
<p id="msg" role="status"></p>

@if ($ready && $state !== '')
<script>
  const state = @json($state);
  const msg = document.getElementById('msg');
  let waba = null, phone = null, code = null, sent = false;

  function say(text) { msg.textContent = text; }

  async function finish() {
    if (sent || !code || !waba) return;
    sent = true;
    say('لحظة، قاعدين نكملو الربط...');
    try {
      const res = await fetch('/api/v1/whatsapp/connect/complete', {
        method: 'POST', headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: JSON.stringify({state, code, waba_id: waba, phone_number_id: phone}),
      });
      const body = await res.json().catch(() => ({}));
      if (res.ok) { say('تم ✅ رقمك مربوط. ارجع لتطبيق شات فلكس.'); document.getElementById('go').hidden = true; }
      else { sent = false; say(body.message || 'صار مشكل. جرّب مرة ثانية.'); }
    } catch (e) { sent = false; say('النت ضعيف. جرّب مرة ثانية.'); }
  }

  window.addEventListener('message', (event) => {
    if (!/(^|\.)facebook\.com$/.test(new URL(event.origin).hostname)) return;
    let data; try { data = JSON.parse(event.data); } catch (e) { return; }
    if (data.type !== 'WA_EMBEDDED_SIGNUP') return;
    if (String(data.event).startsWith('FINISH')) {
      waba = data.data?.waba_id || null; phone = data.data?.phone_number_id || null; finish();
    } else if (data.event === 'CANCEL') {
      say('وقفت الربط قبل ما يكمل. تقدر تعاود.');
    } else if (data.event === 'ERROR') {
      say('ميتا رجّعت مشكل: ' + (data.data?.error_message || 'جرّب مرة ثانية.'));
    }
  });

  window.fbAsyncInit = function () {
    FB.init({appId: @json($appId), autoLogAppEvents: true, xfbml: false, version: @json($version)});
  };

  document.getElementById('go').addEventListener('click', () => {
    if (typeof FB === 'undefined') { say('صفحة فيسبوك ما تحملتش. حدّث الصفحة.'); return; }
    say('');
    FB.login((response) => {
      if (response.authResponse && response.authResponse.code) { code = response.authResponse.code; finish(); }
      else if (!code) { say('ما كملش الدخول لفيسبوك.'); }
    }, {
      config_id: @json($configId), response_type: 'code', override_default_response_type: true,
      extras: {setup: {}, featureType: 'whatsapp_business_app_onboarding', sessionInfoVersion: '3'},
    });
  });
</script>
<script async defer crossorigin="anonymous" src="https://connect.facebook.net/en_US/sdk.js"></script>
@endif
@endsection
