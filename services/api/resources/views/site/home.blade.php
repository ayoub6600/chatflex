@php
  // One page, two languages: Arabic at /, English at /en.
  $t = fn (string $ar, string $english): string => $en ? $english : $ar;
  $v = fn (string $file): string => '/site/'.$file.'?v=1';
  $mail = 'chatflex.aai@gmail.com';
  $stores = config('chatflex.site');
  $title = $t('شات فليكس: مساعد ذكي يحكي ليبي', 'ChatFlex: the AI assistant that speaks Libyan');
  $about = $t(
      'شات فليكس تطبيق ذكاء اصطناعي باللهجة الليبية: دردشة، محادثة صوتية، صور، وضع دراسة، وشخصية تلبّسها وتسمّيها على كيفك.',
      'ChatFlex is an AI app in Libyan Arabic: chat, voice calls, pictures, study mode, and a character you dress and name yourself.',
  );
@endphp
<!doctype html>
<html lang="{{ $en ? 'en' : 'ar' }}" dir="{{ $en ? 'ltr' : 'rtl' }}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{{ $title }}</title>
<meta name="description" content="{{ $about }}">
<meta name="theme-color" content="#0b4456">
<link rel="canonical" href="{{ url($en ? '/en' : '/') }}">
<link rel="alternate" hreflang="ar" href="{{ url('/') }}">
<link rel="alternate" hreflang="en" href="{{ url('/en') }}">
<link rel="icon" type="image/png" href="{{ $v('icon.png') }}">
<link rel="apple-touch-icon" href="{{ $v('icon.png') }}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="ChatFlex">
<meta property="og:title" content="{{ $title }}">
<meta property="og:description" content="{{ $about }}">
<meta property="og:url" content="{{ url($en ? '/en' : '/') }}">
<meta property="og:image" content="{{ url('/site/share.png') }}">
<meta name="twitter:card" content="summary_large_image">
<link rel="preload" href="{{ $v($en ? 'noto-latin.woff2' : 'noto-arabic.woff2') }}" as="font" type="font/woff2" crossorigin>
<style>
  @font-face { font-family: Noto; src: url({{ $v('noto-arabic.woff2') }}) format('woff2'); font-weight: 400 800; font-display: swap; unicode-range: U+0600-06FF, U+200C-200F; }
  @font-face { font-family: Noto; src: url({{ $v('noto-latin.woff2') }}) format('woff2'); font-weight: 400 800; font-display: swap; unicode-range: U+0000-00FF, U+2010-2026; }
  :root { color-scheme: light; --sea: #0b4456; --deep: #072f3d; --ivory: #fffaf5; --ink: #2b211c; --soft: #6d5b51; --orange: #f16622; --press: #c2440c; --amber: #ffb35c; }
  * { box-sizing: border-box; min-width: 0; }
  html { scroll-behavior: smooth; scroll-padding-top: 20px; }
  body { margin: 0; background: var(--ivory); color: var(--ink); font: 17px/1.75 Noto, "Segoe UI", Tahoma, sans-serif; overflow-x: clip; }
  h1, h2, h3, p, ul, ol { margin: 0; }
  h1 { font-size: clamp(36px, 5.4vw, 62px); line-height: 1.28; font-weight: 800; text-wrap: balance; }
  h2 { font-size: clamp(28px, 3.8vw, 44px); line-height: 1.35; font-weight: 800; text-wrap: balance; }
  h3 { font-size: 19px; font-weight: 700; }
  html[lang=en] h1, html[lang=en] h2 { line-height: 1.12; letter-spacing: -.015em; }
  img { display: block; max-width: 100%; height: auto; }
  a { color: inherit; }
  a:focus-visible { outline: 3px solid var(--amber); outline-offset: 3px; border-radius: 6px; }
  .in { max-width: 1160px; margin: 0 auto; padding-inline: 20px; }
  .lead { font-size: clamp(17px, 1.6vw, 20px); max-width: 34em; margin-top: 16px; }

  .top { background: var(--sea); color: #fff; position: relative; overflow: hidden; }
  .top::before { content: ""; position: absolute; inset: 0; background: linear-gradient(#14708a, var(--sea) 70%); }
  .top > * { position: relative; }
  nav { display: flex; align-items: center; gap: 6px 26px; padding-block: 16px; }
  nav a { text-decoration: none; font-weight: 600; font-size: 16px; padding-block: 9px; }
  nav a:hover { text-decoration: underline; text-underline-offset: 6px; }
  nav .name { font-size: 21px; font-weight: 800; margin-inline-end: auto; }
  .hero { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1.08fr); gap: 24px; align-items: center; min-height: 600px; }
  .top .bed { position: absolute; inset: auto 0 0; width: 100%; height: 96px; }
  .words { padding-block: 32px 110px; }
  .act { display: flex; flex-wrap: wrap; align-items: center; gap: 12px 20px; margin-top: 28px; }
  .go { display: inline-block; background: var(--press); color: #fff; text-decoration: none; font-weight: 700; font-size: 18px; padding: 13px 28px; border-radius: 16px; }
  .go:hover { background: #a63808; }
  .soon { font-size: 15px; }
  .pic { position: relative; align-self: end; }
  .pic svg { display: block; width: 100%; height: auto; }
  .say { position: absolute; padding: 9px 17px; border-radius: 20px; font-size: clamp(14px, 1.35vw, 17px); font-weight: 600; line-height: 1.6; background: var(--ivory); color: var(--ink); }
  .say.a { inset-inline-start: 0; top: 13%; border-end-end-radius: 5px; }
  .say.b { inset-inline-end: 0; top: 4%; border-end-start-radius: 5px; background: var(--amber); }
  .say.c { inset-inline-end: 0; top: 31%; border-end-start-radius: 5px; }
  .leg { transform-box: fill-box; transform-origin: 50% 0; animation: sway 5s ease-in-out infinite alternate; }
  .leg:nth-child(even) { animation-duration: 6.4s; animation-direction: alternate-reverse; }
  @keyframes sway { from { transform: rotate(-3deg); } to { transform: rotate(4deg); } }

  .two { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 40px clamp(32px, 7vw, 100px); align-items: center; }
  section { padding-block: clamp(56px, 7.5vw, 104px); }
  .phone { width: min(290px, 78vw); margin-inline: auto; border: 9px solid #171210; border-radius: 42px; overflow: hidden; background: #171210; }
  .phone img { width: 100%; }
  .talk { list-style: none; padding: 0; margin-top: 26px; display: grid; gap: 10px; max-width: 480px; }
  .talk li { padding: 11px 17px; border-radius: 20px; width: fit-content; max-width: 90%; }
  .talk .me { background: #ffdcc4; border-end-start-radius: 5px; }
  .talk .it { background: #fff; border: 1px solid #ecdccf; justify-self: end; border-end-end-radius: 5px; }
  .note { font-size: 14px; color: var(--soft); margin-top: 12px; }

  .voice { background: #171717; color: #f8f5f2; }
  .voice .phone { border-color: #35302d; }
  .marks { padding: 0; list-style: none; margin-top: 22px; display: grid; gap: 14px; max-width: 34em; }
  .marks li { padding-inline-start: 26px; position: relative; }
  .marks li::before { content: ""; position: absolute; inset-inline-start: 0; top: .62em; width: 12px; height: 12px; border-radius: 50%; background: var(--orange); }

  .draw { background: #ffdcc4; }
  .draw img { border-radius: 26px; width: 100%; }

  .study { background: var(--sea); color: #fff; }
  .study .marks li::before { background: var(--amber); }
  .quiz { background: var(--ivory); color: var(--ink); border-radius: 26px; padding: clamp(20px, 3vw, 34px); }
  .quiz p { font-size: 20px; font-weight: 700; margin-bottom: 16px; }
  .quiz ol { list-style: none; padding: 0; display: grid; gap: 10px; }
  .quiz li { border: 1.5px solid #e5d4c8; border-radius: 14px; padding: 9px 16px; }
  .quiz .ok { background: #dff3e4; border-color: #2f8f52; font-weight: 700; }
  .quiz .why { margin: 16px 0 0; font-size: 16px; font-weight: 400; }

  .cast { padding-bottom: 0; text-align: center; }
  .cast .lead { margin-inline: auto; }
  .row { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); max-width: 1160px; margin: 36px auto 0; padding-inline: 12px; }
  .row i { aspect-ratio: 500 / 556; background: url({{ $v('characters.webp') }}) 0 0 / 400% auto no-repeat; }
  .row i:nth-child(2) { background-position-x: 33.333%; } .row i:nth-child(3) { background-position-x: 66.667%; } .row i:nth-child(4) { background-position-x: 100%; }
  .row i:nth-child(n+5) { background-position-y: 100%; }
  .row i:nth-child(6) { background-position-x: 33.333%; } .row i:nth-child(7) { background-position-x: 66.667%; } .row i:nth-child(8) { background-position-x: 100%; }

  .more { background: var(--amber); }
  .more dl { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 30px clamp(24px, 4vw, 56px); margin: 34px 0 0; }
  .more dt { font-size: 20px; font-weight: 800; } .more dd { margin: 4px 0 0; }

  .safe .links { display: grid; gap: 0; align-content: center; }
  .safe .links a { display: block; padding: 18px 0; border-bottom: 1.5px solid #e5d4c8; text-decoration: none; }
  .safe .links a:hover b { text-decoration: underline; text-underline-offset: 5px; }
  .safe .links b { display: block; font-size: 20px; color: var(--press); }

  footer { background: var(--deep); color: #fff; padding-block: 52px 36px; }
  footer .in { display: grid; gap: 28px; }
  footer .end { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 20px; }
  footer .list { display: flex; flex-wrap: wrap; gap: 4px 24px; font-size: 15px; }
  footer .list a { padding-block: 9px; }

  @media (max-width: 820px) {
    nav .far { display: none; }
    .hero, .two { grid-template-columns: minmax(0, 1fr); }
    .hero { gap: 0; }
    .words { padding-block: 20px 12px; }
    .pic { max-width: 500px; width: 100%; margin-inline: auto; }
    .more dl { grid-template-columns: repeat(2, minmax(0, 1fr)); }
    .voice .words2, .study .words2 { order: -1; }
  }
  @media (max-width: 480px) { .more dl { grid-template-columns: minmax(0, 1fr); gap: 20px; } }
  @media (prefers-reduced-motion: reduce) { .leg { animation: none; } html { scroll-behavior: auto; } }
</style>
</head>
<body>
<header class="top">
  <nav class="in" aria-label="{{ $t('القائمة', 'Main') }}">
    <a class="name" href="{{ $en ? '/en' : '/' }}">{{ $t('شات فليكس', 'ChatFlex') }}</a>
    <a class="far" href="#voice">{{ $t('الصوت', 'Voice') }}</a>
    <a class="far" href="#study">{{ $t('الدراسة', 'Study') }}</a>
    <a class="far" href="#characters">{{ $t('الشخصيات', 'Characters') }}</a>
    <a class="far" href="#privacy">{{ $t('الخصوصية', 'Privacy') }}</a>
    @if ($en)
      <a href="/" lang="ar" hreflang="ar">العربية</a>
    @else
      <a href="/en" lang="en" hreflang="en">English</a>
    @endif
  </nav>
  <svg class="bed" viewBox="0 0 1200 100" preserveAspectRatio="none" aria-hidden="true"><path d="M0 62 Q250 0 560 48 T1200 26 V100 H0Z" fill="#08394a"/></svg>
  <div class="in hero">
    <div class="words">
      <h1>{{ $t('احكي بالليبي، وشات فليكس يفهمك', 'Speak Libyan. ChatFlex gets it.') }}</h1>
      <p class="lead">{{ $t('اسأله، كلّمه بصوتك، صوّرله أي حاجة، ولا خليه يذاكر معاك. مساعد ذكي يرد عليك بلهجتك.', 'Ask it, talk to it, show it a photo, or study with it. An AI assistant that answers in the Libyan dialect, and in English when you write in English.') }}</p>
      <div class="act">
        <a class="go" href="/app/">{{ $t('جرّبه توّا من المتصفح', 'Try it in your browser') }}</a>
        @if ($stores['app_store_url'] || $stores['google_play_url'])
          @if ($stores['app_store_url'])<a href="{{ $stores['app_store_url'] }}">App Store</a>@endif
          @if ($stores['google_play_url'])<a href="{{ $stores['google_play_url'] }}">Google Play</a>@endif
        @else
          <span class="soon">{{ $t('قريبًا على الآيفون والأندرويد', 'Coming soon to iPhone and Android') }}</span>
        @endif
      </div>
    </div>
    <div class="pic">
      <svg viewBox="0 0 640 600" role="img" aria-label="{{ $t('أخطبوط شات فليكس في البحر', 'The ChatFlex octopus in the sea') }}">
        <defs>
          <linearGradient id="h" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ffad61"/><stop offset=".5" stop-color="#f16622"/><stop offset="1" stop-color="#bd4c1e"/></linearGradient>
          <linearGradient id="l" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#d14e12"/><stop offset="1" stop-color="#f47a35"/></linearGradient>
        </defs>
        <g fill="none" stroke="#2a8ba3" stroke-width="4"><circle cx="70" cy="330" r="13"/><circle cx="98" cy="282" r="7"/><circle cx="560" cy="412" r="10"/><circle cx="584" cy="376" r="6"/></g>
        <g stroke="url(#l)" stroke-width="44" stroke-linecap="round" fill="none">
          <path class="leg" d="M226 372 C206 452 128 420 104 492"/>
          <path class="leg" d="M264 392 C262 474 196 470 200 546"/>
          <path class="leg" d="M306 398 C310 470 280 500 292 560"/>
          <path class="leg" d="M346 398 C344 470 376 500 362 560"/>
          <path class="leg" d="M386 392 C390 474 456 470 450 546"/>
          <path class="leg" d="M424 372 C446 452 522 420 546 492"/>
        </g>
        <path d="M188 330 C174 170 232 62 325 62 C418 62 476 170 462 330 Q458 412 384 412 H266 Q192 412 188 330Z" fill="url(#h)"/>
        <ellipse cx="258" cy="146" rx="46" ry="24" fill="#fffaf5" opacity=".28" transform="rotate(-32 258 146)"/>
        <g fill="#fffaf5"><circle cx="271" cy="266" r="40"/><circle cx="379" cy="266" r="40"/></g>
        <g fill="#4a2416"><circle cx="280" cy="258" r="20"/><circle cx="388" cy="258" r="20"/></g>
        <g fill="#fffaf5"><circle cx="287" cy="250" r="7"/><circle cx="395" cy="250" r="7"/></g>
        <path d="M296 334 Q325 362 354 334" fill="none" stroke="#4a2416" stroke-width="11" stroke-linecap="round"/>
      </svg>
      <span class="say a" lang="ar" dir="rtl">شن نطيب اليوم؟</span>
      <span class="say b" lang="ar" dir="rtl">اشرحلي الدرس هذا</span>
      <span class="say c" lang="ar" dir="rtl">ارسملي قطوس</span>
    </div>
  </div>
</header>

<main>
<section id="chat">
  <div class="in two">
    <div>
      <h2>{{ $t('تكتبله زي ما تحكي مع صاحبك', 'Write the way you talk to a friend') }}</h2>
      <p class="lead">{{ $t('ما تحتاجش فصحى ولا أوامر معقّدة. اطلب وصفة، رسالة رسمية، فكرة مشروع، ولا شرح لحاجة مش فاهمها.', 'No formal Arabic and no special commands. Ask for a recipe, an official letter, a business idea, or an explanation of something you are stuck on.') }}</p>
      <ul class="talk" lang="ar" dir="rtl">
        <li class="me">نبي نطيب بازين لأربعة، شن نحتاج؟</li>
        <li class="it">باهي! تبي دقيق شعير، لحم، بصل، طماطم، وبهارات. نعطيك المقادير والطريقة خطوة بخطوة؟</li>
        <li class="me">إيه، ودير القائمة باش نشريهم</li>
      </ul>
      <p class="note">{{ $t('محادثة للتوضيح.', 'Sample chat: planning a Libyan bazin dinner for four and asking for a shopping list.') }}</p>
    </div>
    <div class="phone"><img src="{{ $v('app-home.webp') }}" width="640" height="1312" loading="lazy" alt="{{ $t('الشاشة الرئيسية في شات فليكس', 'ChatFlex home screen in Arabic') }}"></div>
  </div>
</section>

<section class="voice" id="voice">
  <div class="in two">
    <div class="phone"><img src="{{ $v('app-voice.webp') }}" width="390" height="844" loading="lazy" alt="{{ $t('المحادثة الصوتية: الأخطبوط يسمع في سؤال عن أحسن مطعم في طرابلس', 'Voice call: the octopus listens to a question about the best restaurant in Tripoli') }}"></div>
    <div class="words2">
      <h2>{{ $t('كلّمه بصوتك، ويرد عليك بصوته', 'Talk out loud and hear it answer') }}</h2>
      <ul class="marks">
        <li><h3>{{ $t('محادثة صوتية', 'Voice calls') }}</h3>{{ $t('تحكي وهو يسمع ويرد، والأخطبوط يتفاعل معاك.', 'You speak, it listens and replies, and the octopus reacts as you go.') }}</li>
        <li><h3>{{ $t('الكاميرا في المكالمة', 'Camera in the call') }}</h3>{{ $t('ورّيه اللي قدامك واسأله عليه.', 'Show it what is in front of you and ask about it.') }}</li>
        <li><h3>{{ $t('الإملاء', 'Dictation') }}</h3>{{ $t('تكلّم بدل ما تكتب، وكلامك يولّي نص.', 'Speak instead of typing and your words become text.') }}</li>
      </ul>
    </div>
  </div>
</section>

<section class="draw" id="images">
  <div class="in two">
    <div>
      <h2>{{ $t('اوصفها وهو يرسمها', 'Describe it and it draws it') }}</h2>
      <p class="lead">{{ $t('اكتب شن تبي واستلم الصورة في نفس المحادثة. وتقدر تبعتله صورة من عندك وتسأله على اللي فيها.', 'Say what you want and get the picture in the same chat. You can also send a photo of your own and ask what is in it.') }}</p>
    </div>
    <img src="{{ $v('app-drawing.webp') }}" width="760" height="709" loading="lazy" alt="{{ $t('طلب رسم أخطبوط برتقالي يشرب في الشاهي، والصورة جت في المحادثة', 'A request for an orange octopus drinking tea, answered with a picture in the chat') }}">
  </div>
</section>

<section class="study" id="study">
  <div class="in two">
    <div class="quiz">
      <p>{{ $t('كم يساوي ٣س + ٥ لما س = ٤؟', 'What is 3x + 5 when x = 4?') }}</p>
      <ol>
        <li>{{ $t('١٢', '12') }}</li>
        <li class="ok">{{ $t('١٧، إجابة صحيحة', '17, correct') }}</li>
        <li>{{ $t('٣٢', '32') }}</li>
      </ol>
      <p class="why">{{ $t('نبدلوا س بأربعة: ٣ × ٤ = ١٢، ونزيدوا ٥ يطلع ١٧.', 'Put 4 in place of x: 3 × 4 = 12, then add 5 to get 17.') }}</p>
    </div>
    <div class="words2">
      <h2>{{ $t('مدرّس صبور في جيبك', 'A patient tutor in your pocket') }}</h2>
      <ul class="marks">
        <li><h3>{{ $t('شرح خطوة بخطوة', 'Step-by-step help') }}</h3>{{ $t('من الابتدائي للشهادة للجامعة.', 'From primary school to the national certificate and university.') }}</li>
        <li><h3>{{ $t('امتحانات تجريبية', 'Practice exams') }}</h3>{{ $t('يصححهالك ويرجع معاك على أخطائك.', 'It marks them and goes back over your mistakes with you.') }}</li>
        <li><h3>{{ $t('ملخصات وبطاقات', 'Summaries and flash cards') }}</h3>{{ $t('صوّر الدرس وهو يلخصه ويجهزلك بطاقات للمراجعة.', 'Photograph the lesson and get a summary with cards to revise from.') }}</li>
      </ul>
    </div>
  </div>
</section>

<section class="cast" id="characters">
  <div class="in">
    <h2>{{ $t('اختار شخصيتك ولبّسها ليبي', 'Pick a character and dress it Libyan') }}</h2>
    <p class="lead">{{ $t('أخطبوط، قطوس، ولا شخص بالشنة والجرد. سمّيه على كيفك، ويقعد معاك في محادثاتك.', 'An octopus, a cat, or a person in a red shenna cap and a jard wrap. Give it a name and it stays with you in your chats.') }}</p>
  </div>
  <div class="row" role="img" aria-label="{{ $t('ثمانية شخصيات بلبس ليبي', 'Eight characters in Libyan dress') }}"><i></i><i></i><i></i><i></i><i></i><i></i><i></i><i></i></div>
</section>

<section class="more">
  <div class="in">
    <h2>{{ $t('وفيه أكثر', 'There is more inside') }}</h2>
    <dl>
      <div><dt>{{ $t('مصاريفي', 'Expenses') }}</dt><dd>{{ $t('صوّر الفاتورة ويسجلها بالدينار في ميزانية شهرك.', 'Photograph a receipt and it goes into your monthly budget in dinars.') }}</dd></div>
      <div><dt>{{ $t('سوق اليوم', 'Market today') }}</dt><dd>{{ $t('أسعار الدولار والذهب والوقود، وتنبيه لما السعر يتغير.', 'Dollar, gold and fuel prices, with alerts when a price moves.') }}</dd></div>
      <div><dt>{{ $t('قصص الأطفال', 'Kids’ stories') }}</dt><dd>{{ $t('قصة جديدة بصوت ليبي، وبطلها ولدك ولا بنتك.', 'A new story in a Libyan voice with your child as the hero.') }}</dd></div>
      <div><dt>{{ $t('ملفات جاهزة', 'Ready files') }}</dt><dd>{{ $t('اطلب PDF، وورد، باوربوينت ولا إكسل من المحادثة.', 'Ask for a PDF, Word, PowerPoint or Excel file right in the chat.') }}</dd></div>
      <div><dt>{{ $t('مترجم صوتي', 'Voice translator') }}</dt><dd>{{ $t('تحكي بلغتك ويترجم للي قدامك.', 'Speak your language and it translates for the person with you.') }}</dd></div>
      <div><dt>{{ $t('تفكير عميق', 'Deep thinking') }}</dt><dd>{{ $t('للأسئلة الصعبة، مع جداول ورسوم بيانية.', 'For harder questions, with tables and charts in the answer.') }}</dd></div>
    </dl>
  </div>
</section>

<section class="safe" id="privacy">
  <div class="in two">
    <div>
      <h2>{{ $t('بياناتك تحت يدك', 'Your data stays in your hands') }}</h2>
      <p class="lead">{{ $t('تقدر تحذف حسابك وكل محادثاتك من التطبيق في أي وقت. وفيه فلاتر للمحتوى المؤذي، وتقدر تبلّغ على أي رد ما عجبكش.', 'Delete your account and every chat from inside the app at any time. Harmful content is filtered, and you can report any reply.') }}</p>
      <p class="note">{{ $t('الذكاء الاصطناعي يغلط أحيانًا، فراجع الإجابات المهمة.', 'AI can make mistakes, so check important answers.') }}</p>
    </div>
    <div class="links">
      <a href="/privacy"><b>{{ $t('سياسة الخصوصية', 'Privacy policy') }}</b>{{ $t('شن نجمعوا وكيف نستعملوه', 'What we collect and how we use it') }}</a>
      <a href="/account/delete"><b>{{ $t('حذف الحساب', 'Delete your account') }}</b>{{ $t('من التطبيق ولا بالإيميل', 'From the app or by email') }}</a>
      <a href="/terms"><b>{{ $t('شروط الاستخدام', 'Terms of use') }}</b>{{ $t('القواعد اللي نمشوا عليها', 'The rules for using ChatFlex') }}</a>
    </div>
  </div>
</section>
</main>

<footer>
  <div class="in">
    <div class="end">
      <h2>{{ $t('ابدا أول محادثة', 'Start your first chat') }}</h2>
      <a class="go" href="/app/">{{ $t('افتح شات فليكس', 'Open ChatFlex') }}</a>
    </div>
    <div class="list">
      <a href="mailto:{{ $mail }}">{{ $t('راسلنا', 'Contact us') }}: <bdi>{{ $mail }}</bdi></a>
      <a href="/privacy">{{ $t('الخصوصية', 'Privacy') }}</a>
      <a href="/terms">{{ $t('الشروط', 'Terms') }}</a>
      <a href="/account/delete">{{ $t('حذف الحساب', 'Delete account') }}</a>
    </div>
  </div>
</footer>
</body>
</html>
