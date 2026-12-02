<!doctype html>
<html lang="{{ app()->getLocale() }}" dir="{{ app()->getLocale() === 'ar' ? 'rtl' : 'ltr' }}">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{{ $subject }}</title></head>
<body style="margin:0;padding:24px 12px;background:#fffaf5;color:#29211d;font-family:Arial,sans-serif;line-height:1.7">
<table role="presentation" style="width:100%;max-width:520px;margin:auto;border-spacing:0">
  <tr><td style="padding:24px 28px;background:#ffffff;border:1px solid #e8ddd4;border-radius:20px">
    <div dir="ltr" style="color:#bd4818;font-size:22px;font-weight:bold">ChatFlex</div>
    <h1 style="font-size:22px;margin:24px 0 12px">{{ $greeting }}</h1>
    @foreach ($introLines as $line)
      <p>{{ $line }}</p>
    @endforeach
    <p style="margin:28px 0"><a href="{{ $actionUrl }}" style="display:inline-block;background:#bf4310;color:#ffffff;text-decoration:none;padding:12px 24px;border-radius:12px;font-weight:bold">{{ $actionText }}</a></p>
    @foreach ($outroLines as $line)
      <p>{{ $line }}</p>
    @endforeach
    <p style="border-top:1px solid #e8ddd4;padding-top:20px;font-size:12px;overflow-wrap:anywhere;word-break:break-all" dir="ltr"><a href="{{ $actionUrl }}" style="color:#9f360c">{{ $actionUrl }}</a></p>
    <p dir="ltr" style="font-size:12px;color:#6b5b50">{{ $salutation }}</p>
  </td></tr>
</table>
</body>
</html>
