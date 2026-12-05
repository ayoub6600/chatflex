<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{{ $title }} — ChatFlex</title>
<style>
  :root { color-scheme: light dark; --bg: #faf6ef; --fg: #1d1915; --muted: #6b6259; --accent: #e8743b; }
  @media (prefers-color-scheme: dark) { :root { --bg: #16130f; --fg: #f6efe4; --muted: #b6aa9b; } }
  body { margin: 0; background: var(--bg); color: var(--fg); font: 17px/1.75 system-ui, -apple-system, "Segoe UI", Tahoma, sans-serif; }
  main { max-width: 760px; margin: 0 auto; padding: 32px 16px 64px; }
  h1 { font-size: 30px; margin: 0 0 4px; } h2 { font-size: 20px; margin-top: 32px; color: var(--accent); }
  .muted { color: var(--muted); font-size: 14px; } section[lang="en"] { direction: ltr; text-align: left; border-top: 1px solid #8884; margin-top: 48px; padding-top: 16px; }
  a { color: var(--accent); }
</style>
</head>
<body><main>@yield('content')</main></body>
</html>
