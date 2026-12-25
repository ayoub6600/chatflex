<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>موقعك الحالي — ChatFlex</title>
<style>
  :root { color-scheme: light dark; --bg: #faf6ef; --fg: #1d1915; --muted: #6b6259; --accent: #e8743b; --ok: #1f8f4e; --bad: #c0392b; }
  @media (prefers-color-scheme: dark) { :root { --bg: #16130f; --fg: #f6efe4; --muted: #b6aa9b; --ok: #4cc983; --bad: #ff8a7a; } }
  * { box-sizing: border-box; }
  body { margin: 0; min-height: 100vh; min-height: 100dvh; display: grid; place-items: center; background: var(--bg); color: var(--fg); font: 17px/1.7 system-ui, -apple-system, "Segoe UI", Tahoma, sans-serif; text-align: center; }
  main { width: 100%; max-width: 420px; padding: 24px; }
  .pin { width: 88px; height: 88px; margin: 0 auto 16px; border-radius: 50%; display: grid; place-items: center; background: color-mix(in srgb, var(--accent) 18%, transparent); }
  .pin svg { width: 44px; height: 44px; fill: var(--accent); }
  .busy .pin { animation: pulse 1.2s ease-in-out infinite; }
  @keyframes pulse { 50% { transform: scale(1.08); } }
  @media (prefers-reduced-motion: reduce) { .busy .pin { animation: none; } }
  h1 { font-size: 24px; margin: 0 0 6px; }
  p { margin: 0 0 14px; }
  .muted { color: var(--muted); font-size: 14px; }
  button { width: 100%; border: 0; border-radius: 16px; padding: 16px; font: inherit; font-weight: 700; background: var(--accent); color: #1d1915; cursor: pointer; }
  button:disabled { opacity: .6; cursor: default; }
  #status { min-height: 1.7em; margin-top: 14px; font-weight: 600; }
  #status.ok { color: var(--ok); } #status.bad { color: var(--bad); }
</style>
</head>
<body><main id="main">
<div class="pin" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="M12 2a7 7 0 0 0-7 7c0 5.2 7 13 7 13s7-7.8 7-13a7 7 0 0 0-7-7Zm0 9.5A2.5 2.5 0 1 1 12 6.5a2.5 2.5 0 0 1 0 5Z"/></svg></div>
@if (! $valid)
  <h1>الرابط هذا انتهى</h1>
  <p>ارجع لشات فلكس واضغط «استعمل موقعي الحالي» من جديد.</p>
@else
  <h1>وين انت توا؟</h1>
  <p>ناخذو موقعك مرة وحدة باش يوصلك الطلب للمكان الصحيح.</p>
  <button id="go" type="button">خذ موقعي الحالي</button>
  <p id="status" role="status" aria-live="polite"></p>
  <p class="muted">الموقع يمشي لحساب شات فلكس{{ $name === '' ? '' : ' باسم «'.$name.'»' }}. لو حد ثاني بعتلك الرابط هذا، سكّر الصفحة.</p>
  <script>
    (function () {
      var button = document.getElementById('go'), status = document.getElementById('status'), main = document.getElementById('main');
      function say(text, kind) { status.textContent = text; status.className = kind || ''; }
      function idle(text) { main.className = ''; button.disabled = false; button.textContent = 'جرّب مرة ثانية'; say(text, 'bad'); }
      button.addEventListener('click', function () {
        if (!navigator.geolocation) { idle('المتصفح ما يعطيش الموقع. ارجع واكتب اسم المكان.'); return; }
        button.disabled = true; main.className = 'busy'; say('لحظة، نحددو في موقعك…');
        navigator.geolocation.getCurrentPosition(function (position) {
          if (position.coords.accuracy > 1500) { idle('الموقع مش دقيق. فعّل «الموقع الدقيق» وجرّب.'); return; }
          fetch(@json('/api/v1/here/'.$token), { method: 'POST', headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
            body: JSON.stringify({ lat: position.coords.latitude, lng: position.coords.longitude }) })
            .then(function (response) {
              if (response.status === 410) { main.className = ''; say('الرابط انتهى. ارجع لشات فلكس واضغط الزر من جديد.', 'bad'); return; }
              if (!response.ok) throw new Error();
              main.className = ''; button.hidden = true; say('وصل موقعك ✅ ارجع لشات فلكس.', 'ok');
            }).catch(function () { idle('ما وصلش، شوف النت وجرّب.'); });
        }, function (error) {
          idle(error.code === 1 ? 'الموقع مقفل على المتصفح. اسمحله من إعدادات التلفون، ولا ارجع واكتب اسم المكان.' : 'ما قدرناش نحددو موقعك. شغّل الموقع وجرّب.');
        }, { enableHighAccuracy: true, timeout: 15000, maximumAge: 30000 });
      });
    })();
  </script>
@endif
</main></body></html>
