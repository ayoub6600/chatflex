# تفعيل الصوت البشري الليبي

بدون هذا الإعداد، المحادثة الصوتية تخدم بصوت التلفون. لصوت طبيعي ليبي:

## Azure (الموصى به: صوت ليبي حقيقي، مجاني لحد 500 ألف حرف في الشهر)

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
