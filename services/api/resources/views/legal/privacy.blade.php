@extends('legal.layout', ['title' => 'سياسة الخصوصية'])
@section('content')
<h1>سياسة الخصوصية</h1>
<p class="muted">شات فلكس (ChatFlex) — آخر تحديث: 25 ديسمبر 2026</p>

<h2>شن نجمعو</h2>
<ul>
  <li><b>الحساب:</b> الاسم والإيميل، ولو دخلت بجوجل ولا أبل ناخدو منهم اسمك وإيميلك بس (ما ناخدوش كلمة السر).</li>
  <li><b>المحادثات:</b> اللي تكتبه وترسله (نص، صور، ملفات، صوت) وردود المساعد، باش تشوف محادثاتك وتكمّلها.</li>
  <li><b>الاشتراكات والمدفوعات:</b> الباقات وسجل الدفع. بيانات البطاقة تتدخل في صفحة مزوّد الدفع (معاملات ولا ليبي باي) وما توصلناش.</li>
  <li><b>الجهاز:</b> رمز الإشعارات لو سمحت بالإشعارات، ونوع النظام.</li>
  <li><b>الكاميرا والمايك:</b> يخدمو بس لما انت تفتحهم في المحادثة الصوتية ولا الكاميرا الحية.</li>
  <li><b>الموقع:</b> ناخذوه بس لما تضغط «استعمل موقعي الحالي» باش نجهزو تاكسي ولا طلبية. نستعملو خريطة OpenStreetMap باش نعرفو اسم المنطقة، ونبعتوه للتطبيق اللي تطلب منه، ويقعد مع بطاقة الطلب في محادثتك. ما نتبعوش موقعك.</li>
</ul>

<h2>كيف نستعملوها</h2>
<ul>
  <li>باش نجاوبوك: رسالتك تتبعت لمزوّد ذكاء اصطناعي يجاوب عليها (مثل DeepSeek وOpenRouter وOpenAI وGoogle Gemini)، والصوت لخدمات تحويل الكلام (Google وMicrosoft Azure).</li>
  <li>باش نحسنو الخدمة ونعلّمو مساعدنا اللهجة الليبية: ممكن نستعملو نصوص محادثات بعد ما نشيلو منها الأسماء وأرقام الهواتف والإيميلات وأي بيانات تعرّف بيك.</li>
  <li>الإشعارات: تذكير بالباقة وأخبار حسابك.</li>
  <li>ما نبيعوش بياناتك، وما نستعملوهاش في إعلانات.</li>
</ul>

<h2>«ساعد ليبو يتعلّم من صوري» (اختياري)</h2>
<p>الإعداد هذا مطفي إلا لو شغّلته انت، وهو للي عمره 18 أو أكثر. لو شغّلته، ناخدو نسخة من الصور اللي يرسمهالك ليبو في المحادثة مع وصفها، باش نعلّمو موديل الرسم متاعنا «نانو ليبو». ما ناخدوش الصور اللي تبعتها انت، ولا الصور المرسومة منها، ولا صورة فيها وجه واضح، ولا صورة عطيتها 👎. نشيلو من الوصف الأسماء والأرقام والإيميلات، ويراجع الصور صاحب ChatFlex قبل التدريب. للتدريب نرفعو الصور في مكان خاص على خدمة تدريب (Kaggle)، ونمسحوها منها بعد التدريب. تقدر توقف في أي وقت من «ذاكرتي»: صورك تتمسح من مجلد التدريب وما تدخلش في التدريب الجاي. لكن نسخة تدرّبت قبل ما توقف ما نقدروش نخلوها تنسى.</p>

<h2>ربط تطبيقاتنا</h2>
<p>لو ربطت حسابك في أطلب ولا تاكسيستا ولا جول ماستر ولا فيس كار، نحفظو مفتاح الربط مشفّر، ونستعملوه بس باش ندوّرو ونجهزو طلبات انت تطلبها. أي طلبية ما تتنفذش إلا لما تضغط «تأكيد». تقدر تفك الربط في أي وقت من صفحة الإضافات.</p>

<h2>مساعد المحل (واتساب وماسنجر وإنستغرام)</h2>
<p>لو صاحب محل ربط رقم واتساب الأعمال ولا صفحة فيسبوك ولا إنستغرام متاعه بشات فلكس، نستقبلو من ميتا (Meta) رسايل زباينه لذاك الحساب: الرقم ولا المعرّف، والاسم الظاهر، ونص الرسالة. نستعملوها بس باش نعرضوها لصاحب المحل في التطبيق، وباش مساعد المحل يرد عليها من المعلومات اللي كتبها صاحب المحل (المنتجات والأسعار والأسئلة)، والرد يتولّد عن طريق مزوّد ذكاء اصطناعي. المساعد يقول إنه مساعد آلي لو انسأل، ويحوّل الزبون لصاحب المحل لما يحتاج إنسان. ما نبعتوش رسايل دعاية من غير ما يبدا الزبون، وما نبيعوش البيانات ولا نستعملوها في إعلانات. صاحب المحل يقدر يوقف المساعد ولا يفك الربط في أي وقت، والزبون يقدر يطلب مسح رسايله بنفس الإيميل تحت.</p>
<p>لو صاحب المحل خلّى رقمه يخدم في تطبيق واتساب بزنس وفي شات فلكس مع بعض، نستقبلو كمان الردود اللي يكتبها هو من التطبيق، وبموافقته المحادثات القديمة اللي في التطبيق (لين آخر 6 شهور) وأسماء جهات الاتصال، باش تبان المحادثة كاملة. المحادثات القديمة ما يرد عليها المساعد.</p>

<h2 id="delete">الحذف والتحكم</h2>
<ul>
  <li>تقدر تمسح أي محادثة من التطبيق.</li>
  <li>تقدر تحذف حسابك وكل بياناتك في أي وقت من داخل التطبيق: الحساب ← «احذف حسابي». الطريقة كاملة في <a href="/account/delete">صفحة حذف الحساب</a>.</li>
</ul>

<h2>الأمان</h2>
<p>الاتصال مشفّر (HTTPS)، والمفاتيح الحساسة مشفّرة في قاعدة البيانات، والوصول للسيرفر محدود.</p>

<h2>الأطفال</h2>
<p>شات فلكس مش موجّه للي عمرهم أقل من 13 سنة.</p>

<h2>تواصل معانا</h2>
<p><a href="mailto:chatflex.aai@gmail.com">chatflex.aai@gmail.com</a></p>

<section lang="en">
<h1>Privacy Policy</h1>
<p class="muted">ChatFlex — last updated December 25, 2026</p>
<p>We collect your account details (name, email; from Google or Apple sign-in only your name and email), what you send in chat (text, photos, files, voice) and the assistant's replies, your plans and payment history (card details are entered on the payment provider's page and never reach us), and your push token if you allow notifications. Camera and microphone are used only while you open voice chat or the live camera. Your location is taken only when you tap "Use my current location" to prepare a ride or a delivery: it goes to OpenStreetMap (to name the area, without your identity) and to the app you order from, and stays with that order card in your chat. We do not track your location.</p>
<p>We use this to answer you: messages are sent to AI providers (such as DeepSeek, OpenRouter, OpenAI and Google Gemini) and voice to speech services (Google, Microsoft Azure). To improve the service and teach our assistant the Libyan dialect, we may use chat text after removing names, phone numbers, emails and other identifying details. We do not sell your data or use it for ads.</p>
<p><b>"Help Libo learn from my pictures" (optional):</b> this is off unless you turn it on, and is for people aged 18 or over. When on, we keep a copy of the pictures Libo draws for you in chat, with their description, to train our own drawing model. We never take photos you send, pictures made from them, pictures with a clear face, or pictures you rated 👎. Names, numbers and emails are removed from the description, and the owner of ChatFlex reviews the pictures before training. For training they are uploaded privately to a training service (Kaggle), and removed from it afterwards. You can stop at any time under "My memory": your pictures are deleted from the training folder and left out of the next training. A version trained before you stopped cannot be made to forget.</p>
<p>If you link Otlop, Taxista, GoalMaster or FaceCar, we keep the link key encrypted and use it only to search and prepare orders you ask for; nothing is ordered until you tap "Confirm". You can unlink at any time.</p>
<p><b>Shop assistant (WhatsApp, Messenger, Instagram):</b> when a shop links its WhatsApp Business number, Facebook Page or Instagram account, we receive from Meta its customers' messages to that account (number or ID, display name, message text). We use them only to show them to the shop in the app and to let the shop assistant reply from the facts the shop entered, with replies generated through an AI provider. The assistant says it is automated when asked and hands the customer to the shop when a person is needed. We do not send promotional messages the customer did not start, and do not sell this data or use it for ads. The shop can stop the assistant or unlink at any time; customers can ask us to delete their messages at the email below.</p>
<p>If the shop keeps its number in the WhatsApp Business app and ChatFlex together, we also receive the replies the shop types in the app and, with the shop's consent, its earlier chats from the app (up to the last 6 months) and contact names, so the full conversation shows. The assistant never answers those earlier chats.</p>
<p id="delete-en"><b>Data deletion:</b> You can delete chats in the app, and delete your account and all its data at any time from the app (Account → Delete my account). See the <a href="/account/delete">account deletion page</a>. ChatFlex is not directed at children under 13.</p>
</section>
@endsection
