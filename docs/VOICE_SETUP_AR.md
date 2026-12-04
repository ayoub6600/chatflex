# تفعيل الصوت البشري الليبي

بدون هذا الإعداد، المحادثة الصوتية تخدم بصوت التلفون. لصوت طبيعي ليبي:

## صوت شات فليكس الخاص: Chatterbox (المعتمد من المالك، 4 ديسمبر 2026)

نموذج مفتوح المصدر برخصة MIT، نملكوه ونقدروا نطوروه. يستنسخ الصوت من مقطع 10 ثواني
(`services/voice/voices/female.wav` و`male.wav`)، ويتحكم في الإحساس حسب نبرة الرد
(فرح، حزن، هدوء، دافئ). الخدمة في `services/voice` واللارافيل يكلمها بتوكن مشترك.

السرعة: على كرت شاشة الرد يطلع تقريبًا في نفس وقته. على معالج عادي (4 أنوية) جملة
مدتها 7 ثواني تاخذ حوالي 30 ثانية، ويحتاج حوالي 7 جيجا رام.

### التشغيل على Modal (كرت شاشة، يدفع بالثانية وينطفي لما ما فيش كلام)

1. المالك يعمل حساب على https://modal.com بنفسه.
2. على الماك: `pip install modal && modal setup` (يفتح المتصفح لتسجيل الدخول).
3. ولّد توكن طويل عشوائي (مثلًا `openssl rand -hex 32`) وخلّيه سري.
4. `modal secret create chatflex-voice VOICE_TOKEN=<التوكن>`
5. من مجلد `services/voice`: `modal deploy modal_app.py` ← يطبع رابط https.
6. في السيرفر، في `/home/chatflex/deploy/shared/.env`:

```
CHATFLEX_SPEECH_PROVIDER=chatterbox
CHATFLEX_VOICE_URL=<رابط Modal>
CHATFLEX_VOICE_TOKEN=<نفس التوكن>
CHATFLEX_VOICE_SPEAKER=female
```

`female` صوت بنت و`male` صوت راجل. بعدها `php artisan migrate --force` و`php artisan config:cache`.

### السيرفرات المجانية (بدون كرت شاشة) وتوزيع الصوت

مين يسمع أي صوت:

- **مشترك عنده دقايق صوت في باقته، أو المالك:** Modal (كرت شاشة، سريع)، ولو طاح يكمّل على السيرفرات المجانية.
- **الدقايق المجانية اليومية:** السيرفرات المجانية لو مضبوطة، وإلا صوت التلفون. ما يصرفش من Modal أبدًا.
- **مشترك خلصت دقايق باقته:** يكمّل يتكلم بنفس الطريقة، ويطلعله تنبيه يفتح الباقات.

> 4 ديسمبر 2026: جربنا السيرفرات المجانية (4 أنوية بدون كرت شاشة) وطلعت بطيئة جدًا: 12 لين 27 ضعف مدة الكلام.
> المالك اختار صوت التلفون للمجاني، وتطفّت الخدمة على 72.60.39.196 و72.62.57.18 (`systemctl disable --now chatflex-voice`، الملفات باقية).
> فـ `CHATFLEX_VOICE_STANDARD_URLS` فاضي في الإنتاج.
- **بلا باقة وخلص المجاني:** تتقفل المكالمة وتطلع بطاقة الاشتراك.

السيرفرات المجانية تاخذ دور بالتناوب. لو سيرفر قال «مشغول» يتأخر للآخر 15 ثانية، ولو ما ردّش يتأخر دقيقة.

كل سيرفر مجاني يحمي تطبيقاته: الخدمة تقيس كل ثانيتين قداش باقي البرامج على السيرفر تستعمل من المعالج
(من غير الصوت نفسه). لو فاتت `VOICE_MAX_OTHERS_SHARE` (0.5 في صورة Docker)، أو كان فيه أكثر من
`VOICE_MAX_WAITING` ردود تستنى، ترد «busy» والـ API يجرب اللي بعده، ولو الكل مشغول يرجع لصوت التلفون.

التركيب على أي سيرفر (Docker بحدود، وأولوية أقل من باقي التطبيقات):

```
docker build -t chatflex-voice services/voice
docker run -d --name chatflex-voice --restart unless-stopped \
  --cpus=3 --cpu-shares=256 --memory=8g --memory-swap=8g \
  -p 127.0.0.1:8077:8077 -e VOICE_TOKEN=<التوكن> -e VOICE_THREADS=3 \
  -v chatflex-voice-cache:/cache chatflex-voice
```

- على نفس سيرفر شات فليكس: `http://127.0.0.1:8077` (HTTP مسموح بس لنفس الجهاز).
- على سيرفر ثاني: لازم https، بدومين فرعي وnginx قدامه.

```
CHATFLEX_VOICE_URL=<رابط Modal>
CHATFLEX_VOICE_STANDARD_URLS=http://127.0.0.1:8077,https://voice2.example.com
```

### قاموس النطق الليبي

من لوحة الأدمن ← التعليم ← **النطق**: تكتب الكلمة كيف تجي في الرد، وكيف لازم تنقال
(بالتشكيل مثل `شِنْ` أو بكتابة ليبية). الصوت يبدّلها قبل ما يتكلم، والرد المكتوب في الشات
ما يتغيرش. فيه خانة «جرّب جملة» تورّيك كيف الصوت حيقراها. القاموس يشتغل مع أي مزود صوت.

## Azure (بديل: صوت ليبي جاهز، مجاني لحد 500 ألف حرف في الشهر، لكن مش ملكنا)

1. ادخل https://portal.azure.com وسوي حساب (ممكن يطلب بطاقة للتحقق فقط).
2. Create a resource ← ابحث عن **Speech** ← Create.
3. اختار Region قريب (مثلًا `westeurope`) و Pricing tier: **Free F0**.
4. بعد ما يتعمل، افتح **Keys and Endpoint** وانسخ **KEY 1** واسم الـ Region.
5. في السيرفر، في ملف `/home/chatflex/deploy/shared/.env` زيد:

```
CHATFLEX_SPEECH_PROVIDER=azure
AZURE_SPEECH_KEY=<المفتاح>
AZURE_SPEECH_REGION=westeurope
CHATFLEX_AZURE_VOICE=ar-LY-ImanNeural
```

`ar-LY-ImanNeural` صوت بنت، `ar-LY-OmarNeural` صوت راجل.
6. `php artisan config:cache` و`php artisan migrate --force` في الإصدار الحالي.

لا ترسل المفتاح في الدردشة أو Git.

## Gemini (صوت بشري بلهجة ليبية، مجاني من AI Studio)

1. ادخل https://aistudio.google.com بحساب Google، واضغط Get API key ثم Create API key.
2. حط المفتاح في `/home/chatflex/deploy/shared/.env` على السيرفر فقط:

```
CHATFLEX_SPEECH_PROVIDER=gemini
GEMINI_API_KEY=<المفتاح>
CHATFLEX_GEMINI_FREE_PROJECT_CONFIRMED=true
# لما يتفعّل Modal: المشتركين في دقايق باقتهم يسمعوا صوتنا على الـ GPU
# CHATFLEX_SPEECH_PREMIUM_PROVIDER=chatterbox
```

3. `php artisan config:cache` في الإصدار الحالي.

يبدأ بالموديل `gemini-3.8-flash-tts`، ولما يوصل الحد المجاني (429) يتحوّل وحده لـ
`gemini-3.8-flash-lite-tts`، ولو الاثنين وصلوا الحد يرجع التطبيق لصوت التلفون. Google
ما تنشرش أرقام الحد المجاني للصوت؛ تشوفها لمشروعك في صفحة Rate limits في AI Studio.

الفئة المجانية لـ Gemini ممكن تستعمل المحتوى لتحسين خدمات Google؛ ما تستعملهاش لبيانات حساسة.
