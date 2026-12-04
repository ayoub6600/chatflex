<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
    <meta name="robots" content="noindex, nofollow">
    {{-- The production gateway refuses a Referer for our domain; the response header says the same. --}}
    <meta name="referrer" content="same-origin">
    <title>شات فليكس · الدفع بالبطاقة</title>
    <style>
        :root { color-scheme: light dark; --bg: #fbf4ee; --card: rgba(255,255,255,.82); --ink: #171717; --muted: #6b6259; --brand: #f26b1d; --ok: #0a7d3c; --bad: #b42318; }
        @media (prefers-color-scheme: dark) { :root { --bg: #14110f; --card: rgba(40,34,30,.82); --ink: #f5efe9; --muted: #b3a79c; --ok: #4ade80; --bad: #f87171; } }
        html, body { margin: 0; min-height: 100%; background: var(--bg); color: var(--ink); font-family: -apple-system, "SF Arabic", "Segoe UI", Tahoma, Arial, sans-serif; }
        body { background-image: radial-gradient(circle at 10% 0%, rgba(242,107,29,.25), transparent 55%), radial-gradient(circle at 100% 60%, rgba(245,166,35,.18), transparent 50%); }
        .wrap { display: flex; align-items: center; justify-content: center; min-height: 100vh; padding: 24px 16px; box-sizing: border-box; }
        .panel { width: 100%; max-width: 380px; background: var(--card); backdrop-filter: blur(20px); -webkit-backdrop-filter: blur(20px); border: 1px solid rgba(255,255,255,.35); border-radius: 24px; padding: 28px 22px; text-align: center; box-shadow: 0 10px 30px rgba(0,0,0,.10); }
        h1 { font-size: 19px; margin: 0 0 8px; }
        p { margin: 6px 0; font-size: 14px; color: var(--muted); line-height: 1.7; }
        .amount { font-size: 28px; font-weight: 800; color: var(--brand); margin: 4px 0 10px; }
        .ref { font-family: ui-monospace, Menlo, monospace; direction: ltr; font-size: 13px; }
        .ok { color: var(--ok); } .bad { color: var(--bad); }
        .spin { width: 34px; height: 34px; margin: 0 auto 16px; border: 3px solid var(--brand); border-top-color: transparent; border-radius: 50%; animation: s 1s linear infinite; }
        @keyframes s { to { transform: rotate(360deg); } }
        @media (prefers-reduced-motion: reduce) { .spin { animation: none; } }
    </style>
</head>
<body>
<div class="wrap"><div class="panel">
    <div class="amount">{{ $amount }} د.ل</div>
    @if ($state === 'ready')
        <div class="spin" id="spin"></div>
        <h1 id="title">نفتحولك صفحة الدفع الآمنة…</h1>
        <p id="note">ما تسكرش الصفحة لين تكمل العملية.</p>
    @elseif ($state === 'already_paid')
        <h1 class="ok">العملية تمّت</h1>
        <p>باقتك تفعّلت. ارجع للتطبيق.</p>
    @elseif ($state === 'closed')
        <h1 class="bad">العملية هذي انتهت</h1>
        <p>ارجع للمحفظة في التطبيق وابدأ دفع جديد.</p>
    @else
        <h1 class="bad">الدفع بالبطاقة مش متاح توا</h1>
        <p>جرّب بعدين، ولا اشحن بكرت.</p>
    @endif
    <p class="ref">{{ $reference }}</p>
</div></div>

@if ($state === 'ready')
<script src="{{ $domain }}/js/lightbox.js"></script>
<script>
(function () {
    var checkout = @json($checkout);
    var urls = @json($urls);
    var finished = false;

    function show(kind, title, note) {
        var spin = document.getElementById('spin');
        if (spin) { spin.style.display = 'none'; }
        var t = document.getElementById('title');
        t.textContent = title;
        t.className = kind;
        document.getElementById('note').textContent = note;
    }

    // Reports what the gateway said, retrying if the network drops. The server decides.
    function post(url, body, attempt) {
        attempt = attempt || 0;
        return fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' }, body: JSON.stringify(body || {}) })
            .then(function (r) { if (!r.ok) { throw new Error('http'); } return r.json(); })
            .catch(function (e) {
                if (attempt < 3) {
                    return new Promise(function (resolve) { setTimeout(resolve, 1200 * (attempt + 1)); })
                        .then(function () { return post(url, body, attempt + 1); });
                }
                throw e;
            });
    }

    function parse(data) {
        if (typeof data === 'string') { try { return JSON.parse(data); } catch (e) { return {}; } }
        return data || {};
    }

    window.addEventListener('load', function () {
        if (typeof Lightbox === 'undefined') {
            show('bad', 'ما قدرناش نفتحوا صفحة الدفع', 'تأكد من النت وجرّب مرة ثانية.');
            return;
        }
        Lightbox.Checkout.configure = {
            MID: checkout.MID,
            TID: checkout.TID,
            AmountTrxn: checkout.AmountTrxn,
            MerchantReference: checkout.MerchantReference,
            TrxDateTime: checkout.TrxDateTime,
            SecureHash: checkout.SecureHash,
            AdditionalCustomerData: { TokenCustomerId: checkout.TokenCustomerId, TokenCustomerSession: checkout.TokenCustomerSession },
            showCloseButton: false,
            allowCancel: true,
            completeCallback: function (data) {
                if (finished) { return; }
                finished = true;
                show('', 'نتأكدوا من الدفع…', 'نسألوا البنك توا.');
                post(urls.complete, parse(data)).then(function (res) {
                    if (res.paid) {
                        show('ok', 'تم الدفع', 'باقتك تفعّلت. ارجع للتطبيق.');
                    } else {
                        show('bad', 'الدفع قيد التأكيد', 'أول ما البنك يأكد، باقتك تتفعّل وحدها. تقدر ترجع للتطبيق.');
                    }
                }).catch(function () {
                    show('bad', 'ما قدرناش نأكدوا توا', 'لو انخصم من بطاقتك، باقتك تتفعّل وحدها أول ما البنك يأكد.');
                });
            },
            errorCallback: function () {
                if (finished) { return; }
                finished = true;
                show('bad', 'الدفع ما كملش', 'ما انخصم شي. تقدر تجرّب مرة ثانية.');
                post(urls.failed, {}).catch(function () {});
            },
            cancelCallback: function () {
                if (finished) { return; }
                finished = true;
                show('bad', 'تم إلغاء الدفع', 'ما انخصم شي.');
                post(urls.cancel, {}).catch(function () {});
            }
        };
        Lightbox.Checkout.showLightbox();
    });
})();
</script>
@endif
</body>
</html>
