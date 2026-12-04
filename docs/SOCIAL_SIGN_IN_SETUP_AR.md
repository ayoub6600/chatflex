# تفعيل «المتابعة باستخدام Google» و«المتابعة باستخدام Apple»

الأزرار مخفية لين تتضبط هذه القيم. كلها معرّفات عامة (مش أسرار)، وما نحتاجوش أي كلمة سر أو Client Secret.

## Apple — للتطبيق (iOS)

1. ادخل https://developer.apple.com/account ← **Certificates, Identifiers & Profiles** ← **Identifiers**.
2. افتح `com.chatflex.chatflexCustomer` ← فعّل **Sign in with Apple** ← **Save**.

## Apple — للموقع (الويب)

1. في **Identifiers** اضغط **+** ← **Services IDs** ← Continue.
2. Description: `ChatFlex Web`، Identifier: `com.chatflex.web` ← Register.
3. افتحه، فعّل **Sign in with Apple** ← **Configure**:
   - Primary App ID: `com.chatflex.chatflexCustomer`
   - Domains: `chatflex.aljidartech.com`
   - Return URLs: `https://chatflex.aljidartech.com/app/`
4. Save ← Continue ← Save.

## Google

1. ادخل https://console.cloud.google.com ← سوّي مشروع `ChatFlex` (أو استعمل واحد موجود).
2. **APIs & Services** ← **OAuth consent screen** (Google Auth Platform): اسم التطبيق `ChatFlex`، إيميل الدعم، والدومين المسموح `aljidartech.com`. خليه **External** واعمل **Publish app**.
3. **Clients** ← **Create client** ← **Web application**:
   - Authorized JavaScript origins: `https://chatflex.aljidartech.com`
   - انسخ **Client ID**.
4. **Create client** مرة ثانية ← **iOS**:
   - Bundle ID: `com.chatflex.chatflexCustomer`
   - انسخ **Client ID** و**iOS URL scheme**.

## القيم على السيرفر

في `/home/chatflex/deploy/shared/.env`:

```
CHATFLEX_GOOGLE_WEB_CLIENT_ID=<Web Client ID>
CHATFLEX_GOOGLE_IOS_CLIENT_ID=<iOS Client ID>
CHATFLEX_APPLE_BUNDLE_ID=com.chatflex.chatflexCustomer
CHATFLEX_APPLE_WEB_SERVICE_ID=com.chatflex.web
CHATFLEX_APPLE_WEB_REDIRECT_URI=https://chatflex.aljidartech.com/app/
```

ثم `php artisan migrate --force` و`php artisan config:cache`.

مهم: قبل ما تحط `CHATFLEX_GOOGLE_IOS_CLIENT_ID` على السيرفر، لازم الـ **iOS URL scheme** يتحط في
`apps/customer_app/ios/Flutter/SignIn.xcconfig` (`GOOGLE_REVERSED_CLIENT_ID`) ويطلع بنسخة TestFlight جديدة،
وإلا زر Google في الآيفون يفتح وما يرجعش للتطبيق.

## كيف يشتغل

- التطبيق ياخذ ID token من Google أو Apple ويبعته لـ `POST /api/v1/auth/social`.
- السيرفر يتأكد من التوقيع بمفاتيح Google/Apple العامة، ومن الجهة المصدرة، والـ audience، والصلاحية، والـ nonce في Apple.
- لو الحساب مربوط قبل: يدخل عليه. لو لا: الإيميل المؤكد من Google/Apple يتربط بالحساب اللي عنده نفس الإيميل، أو يتعمل حساب جديد مؤكد.
- لو الحساب القديم إيميله مش مؤكد، الربط يلغي كلمة السر القديمة وكل الجلسات (حماية من واحد سجل بإيميل مش متاعه).
- Apple ساعات يعطي إيميل مخفي (`privaterelay.appleid.com`)؛ هذا عادي ويتعامل كحساب منفصل إلا لو الحساب مربوط قبل.
- أندرويد: الأزرار مخفية حاليًا.
