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

### التشغيل على سيرفر عادي (بطيء، بدون كرت شاشة)

`docker build -t chatflex-voice services/voice` ثم
`docker run -d --restart unless-stopped -p 127.0.0.1:8077:8077 -e VOICE_TOKEN=<التوكن> -v chatflex-voice-cache:/cache chatflex-voice`
و`CHATFLEX_VOICE_URL=http://127.0.0.1:8077` (HTTP مسموح بس لنفس الجهاز).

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

## Gemini (بديل: يتكلم بإحساس، حدود مجانية قليلة)

```
CHATFLEX_SPEECH_PROVIDER=gemini
GEMINI_API_KEY=<المفتاح>
CHATFLEX_GEMINI_FREE_PROJECT_CONFIRMED=true
```

الفئة المجانية لـ Gemini ممكن تستعمل المحتوى لتحسين خدمات Google؛ ما تستعملهاش لبيانات حساسة.
