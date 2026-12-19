@php
  use App\Domains\Sharing\ChatShares;
  $title = $shared === null ? 'الرابط موقّف' : $shared['title'];
@endphp
<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<title>{{ $title }} — ChatFlex</title>
<meta property="og:title" content="دردشة من شات فليكس: {{ $title }}">
<meta property="og:description" content="افتحها وكمّلها في شات فليكس 🐙">
<meta property="og:site_name" content="ChatFlex">
<style>
  :root { color-scheme: light dark; --bg: #faf6ef; --fg: #1d1915; --muted: #6b6259; --accent: #e8743b; --me: #e8743b22; --it: #ffffff; --line: #0001; }
  @media (prefers-color-scheme: dark) { :root { --bg: #14110e; --fg: #f6efe4; --muted: #b6aa9b; --me: #e8743b26; --it: #221d18; --line: #fff1; } }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--bg); color: var(--fg); font: 16px/1.7 system-ui, -apple-system, "Segoe UI", Tahoma, sans-serif; }
  header { position: sticky; top: 0; z-index: 2; background: color-mix(in srgb, var(--bg) 88%, transparent); backdrop-filter: blur(10px); border-bottom: 1px solid var(--line); }
  .top { max-width: 760px; margin: 0 auto; padding: 12px 16px; display: flex; align-items: center; gap: 10px; }
  .top b { font-size: 17px; flex: 1; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
  .brand { font-weight: 800; color: var(--accent); white-space: nowrap; }
  main { max-width: 760px; margin: 0 auto; padding: 16px 16px 150px; }
  .msg { display: flex; margin: 10px 0; }
  .msg.user { justify-content: flex-start; }
  .msg.assistant { justify-content: flex-end; }
  .bubble { max-width: 88%; padding: 10px 14px; border-radius: 18px; background: var(--it); border: 1px solid var(--line); overflow-wrap: anywhere; }
  .user .bubble { background: var(--me); border-color: #e8743b44; border-top-right-radius: 6px; }
  .assistant .bubble { border-top-left-radius: 6px; }
  .bubble p { margin: 0; } .bubble h3 { margin: 6px 0 2px; font-size: 17px; color: var(--accent); }
  .bubble a { color: var(--accent); }
  .pic { max-width: 100%; border-radius: 14px; margin-top: 8px; display: block; }
  .tbl { overflow-x: auto; margin: 8px 0; border-radius: 12px; border: 1px solid var(--line); }
  table { border-collapse: collapse; width: 100%; font-size: 14px; }
  th { background: #e8743b22; color: var(--accent); text-align: start; }
  th, td { padding: 7px 10px; border-bottom: 1px solid var(--line); white-space: nowrap; }
  tr:nth-child(even) td { background: #8881; }
  .chart { margin: 10px 0; padding: 10px 12px; border-radius: 14px; border: 1px solid var(--line); }
  .chart figcaption { font-weight: 700; margin-bottom: 6px; }
  .row { display: flex; align-items: center; gap: 8px; margin: 4px 0; font-size: 13px; }
  .lbl { width: 30%; color: var(--muted); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .bars { flex: 1; display: flex; flex-wrap: wrap; align-items: center; gap: 4px 6px; }
  .bar { height: 12px; border-radius: 6px; min-width: 3px; animation: grow .9s ease-out; transform-origin: right; }
  .s0 { background: #e8743b; } .s1 { background: #3b9be8; } .s2 { background: #43b581; }
  .val { font-variant-numeric: tabular-nums; direction: ltr; }
  @keyframes grow { from { transform: scaleX(0); } }
  .photo { color: var(--muted); font-size: 14px; }
  .cta { position: fixed; bottom: 0; inset-inline: 0; background: color-mix(in srgb, var(--bg) 92%, transparent); backdrop-filter: blur(12px); border-top: 1px solid var(--line); }
  .cta div { max-width: 760px; margin: 0 auto; padding: 12px 16px 18px; }
  .go { display: block; text-align: center; background: var(--accent); color: #fff; text-decoration: none; font-weight: 800; padding: 13px; border-radius: 14px; font-size: 17px; }
  .hint { color: var(--muted); font-size: 13px; text-align: center; margin: 8px 0 0; }
  .hint button { font: inherit; color: var(--accent); background: none; border: 0; text-decoration: underline; cursor: pointer; padding: 0; }
  .gone { text-align: center; padding: 80px 16px; }
</style>
</head>
<body>
<header><div class="top"><b>{{ $title }}</b><span class="brand">🐙 ChatFlex</span></div></header>
@if ($shared === null)
  <main class="gone">
    <h2>الرابط هذا موقّف ولا مش موجود</h2>
    <p>صاحب الدردشة وقّف المشاركة، ولا الرابط فيه غلط.</p>
    <p><a class="go" href="/app/">افتح شات فليكس</a></p>
  </main>
@else
  <main>
    @foreach ($shared['messages'] as $message)
      <div class="msg {{ $message['role'] === 'user' ? 'user' : 'assistant' }}">
        <div class="bubble">
          @if ($message['role'] === 'user')
            {!! nl2br(e($message['content'])) !!}
          @else
            {!! ChatShares::html($message['content']) !!}
          @endif
          @if ($message['has_image'])<div class="photo">📷 صورة</div>@endif
        </div>
      </div>
    @endforeach
  </main>
  <div class="cta"><div>
    <a class="go" href="/app/?share={{ $token }}">كمّلها في شات فليكس 🐙</a>
    <p class="hint">عندك التطبيق على تلفونك؟ <button type="button" id="copy">انسخ الرابط</button> وابعته في أي دردشة في شات فليكس، وتتفتح عندك تكمّلها.</p>
  </div></div>
  <script>
    document.getElementById('copy').addEventListener('click', function () {
      navigator.clipboard.writeText(@json($url)).then(() => { this.textContent = 'تنسخ ✓'; });
    });
  </script>
@endif
</body>
</html>
