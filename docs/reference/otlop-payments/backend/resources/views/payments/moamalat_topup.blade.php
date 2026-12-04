<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
    <meta name="robots" content="noindex, nofollow">
    {{-- The production gateway refuses a non-empty Referer for our domain; the response header says the same. --}}
    <meta name="referrer" content="same-origin">
    <title>الدفع الإلكتروني الآمن</title>
    <style>
        :root { color-scheme: light dark; --bg: #f6f7f9; --card: #fff; --ink: #14181f; --muted: #667085; --ok: #0a7d3c; --bad: #b42318; }
        @media (prefers-color-scheme: dark) { :root { --bg: #0f1216; --card: #181c22; --ink: #f2f4f7; --muted: #98a2b3; --ok: #4ade80; --bad: #f87171; } }
        html, body { margin: 0; min-height: 100%; background: var(--bg); color: var(--ink); font-family: -apple-system, "Segoe UI", Tahoma, Arial, sans-serif; }
        .wrap { display: flex; align-items: center; justify-content: center; min-height: 100vh; padding: 24px 16px; box-sizing: border-box; }
        .panel { width: 100%; max-width: 380px; background: var(--card); border-radius: 16px; padding: 28px 22px; text-align: center; box-shadow: 0 6px 24px rgba(0,0,0,.08); }
        h1 { font-size: 18px; margin: 0 0 8px; }
        p { margin: 6px 0; font-size: 14px; color: var(--muted); line-height: 1.6; }
        .ok { color: var(--ok); } .bad { color: var(--bad); }
        .spin { width: 34px; height: 34px; margin: 0 auto 16px; border: 3px solid var(--muted); border-top-color: transparent; border-radius: 50%; animation: s 1s linear infinite; }
        @keyframes s { to { transform: rotate(360deg); } }
        @media (prefers-reduced-motion: reduce) { .spin { animation: none; } }
    </style>
</head>
<body>
<div class="wrap"><div class="panel" id="panel">
    @if ($state === 'ready')
        <div class="spin" id="spin"></div>
        <h1 id="title">جارٍ فتح صفحة الدفع الآمن…</h1>
        <p id="note">لا تُغلق هذه الصفحة حتى تكتمل العملية.</p>
    @elseif ($state === 'already_paid')
        <h1 class="ok">تم إتمام هذه العملية</h1>
        <p>تمت إضافة الرصيد إلى محفظتك.</p>
    @elseif ($state === 'closed')
        <h1 class="bad">انتهت هذه العملية</h1>
        <p>ارجع إلى المحفظة وابدأ عملية شحن جديدة.</p>
    @else
        <h1 class="bad">الدفع الإلكتروني غير متاح حالياً</h1>
        <p>يرجى المحاولة لاحقاً أو استخدام وسيلة أخرى.</p>
    @endif
</div></div>

@if ($state === 'ready')
<script src="{{ $domain }}/js/lightbox.js"></script>
<script>
(function () {
    var checkout = @json($checkout);
    var urls = @json($urls);
    var finished = false;

    // Plain strings to the app (same contract as the Taxista apps): done | review | error | cancel.
    // The app then asks GET /api/payment/moamalat/{id}/status; nothing here can credit a wallet.
    function notify(message) {
        try { if (window.PaymentChannel) { window.PaymentChannel.postMessage(message); } } catch (e) {}
    }

    function show(kind, title, note) {
        var spin = document.getElementById('spin');
        if (spin) { spin.style.display = 'none'; }
        var t = document.getElementById('title');
        t.textContent = title;
        t.className = kind;
        document.getElementById('note').textContent = note;
    }

    // The server decides whether money arrived; this only reports what the gateway said, retrying if the network drops.
    function post(url, body, attempt) {
        attempt = attempt || 0;
        return fetch(url, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
            body: JSON.stringify(body || {})
        }).then(function (r) {
            if (!r.ok) { throw new Error('http'); }
            return r.json();
        }).catch(function (e) {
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
            show('bad', 'تعذّر فتح صفحة الدفع', 'تحقق من الاتصال بالإنترنت ثم حاول مجدداً.');
            notify('error');
            return;
        }
        Lightbox.Checkout.configure = {
            MID: checkout.MID,
            TID: checkout.TID,
            AmountTrxn: checkout.AmountTrxn,
            MerchantReference: checkout.MerchantReference,
            TrxDateTime: checkout.TrxDateTime,
            SecureHash: checkout.SecureHash,
            // This customer's own id in the gateway's card vault (the script's built-in default is one id shared by
            // every customer).
            AdditionalCustomerData: {
                TokenCustomerId: checkout.TokenCustomerId,
                TokenCustomerSession: checkout.TokenCustomerSession
            },
            showCloseButton: false,
            allowCancel: true,
            completeCallback: function (data) {
                if (finished) { return; }
                finished = true;
                show('', 'جارٍ تأكيد العملية…', 'يتم التحقق من الدفع لدى البنك.');
                post(urls.complete, parse(data)).then(function (res) {
                    if (res.credited) {
                        show('ok', 'تمت العملية بنجاح', 'تمت إضافة الرصيد إلى محفظتك.');
                        notify('done');
                    } else {
                        show('bad', 'العملية قيد التأكيد', 'لم تتم إضافة الرصيد بعد. سنضيفه تلقائياً فور تأكيد البنك.');
                        notify('review');
                    }
                }).catch(function () {
                    show('bad', 'تعذّر تأكيد العملية', 'تحقق من رصيد محفظتك، وإن تم الخصم من بطاقتك ولم يُضف الرصيد فتواصل مع الدعم.');
                    notify('review');
                });
            },
            errorCallback: function (data) {
                if (finished) { return; }
                finished = true;
                show('bad', 'لم تكتمل عملية الدفع', 'لم يتم خصم أي مبلغ. يمكنك المحاولة مرة أخرى.');
                post(urls.failed, {}).catch(function () {});
                notify('error');
            },
            cancelCallback: function () {
                if (finished) { return; }
                finished = true;
                show('bad', 'تم إلغاء عملية الدفع', 'لم يتم خصم أي مبلغ.');
                post(urls.cancel, {}).catch(function () {});
                notify('cancel');
            }
        };
        Lightbox.Checkout.showLightbox();
    });
})();
</script>
@endif
</body>
</html>
