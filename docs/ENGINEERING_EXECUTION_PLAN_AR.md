# ChatFlex — خطة التنفيذ الهندسية بمستوى شركة

> الواجهة: Flutter/Dart. الخادم: Laravel/PHP. البداية: Modular Monolith، لا Microservices. هذه الخطة تسبق البرمجة الفعلية.

## القرار التنفيذي

نبني أولًا مسارًا عموديًا واحدًا كاملًا:

`تجربة فاتورة → حساب عرض → شراء باقة → إضافة رصيد → تنفيذ تعديل صورة → نتيجة → خصم → ظهور العملية في الإدارة`

لا نبدأ بعشرات الشاشات المنفصلة. المسار العمودي يثبت أن المنتج والمال والتنفيذ والتدقيق يعملون معًا.

## حقيقة الـtokens المجانية

- الـSkills ومستودعات GitHub هي كود أو تعليمات؛ لا تنتج رصيد API من نفسها.
- تنزيل أوزان نموذج مفتوح المصدر مجاني لا يعني أن تشغيله مجاني؛ يحتاج GPU وخادم ومراقبة.
- أي نظام ينشئ حسابات متعددة أو يدوّر مفاتيح لتجاوز الحدود أو يستعمل مفاتيح مسربة مرفوض تقنيًا وتجاريًا.
- المجاني الرسمي يصلح للتطوير والاختبارات ببيانات غير حساسة، وليس وعدًا لزبائن يدفعون.
- الإنتاج يستخدم حسابات شركة وواجهات رسمية وحدود إنفاق واتفاقات واضحة.

### ما يمكن استعماله بأمان في التطوير

| المصدر | الاستعمال | القيد |
|---|---|---|
| Mock Provider محلي | أغلب التطوير والاختبارات | بلا تكلفة ولا نتيجة AI فعلية |
| OpenRouter Free | تجارب يدوية محدودة | حدود يومية ومن دون SLA إنتاجي |
| Gemini Free Tier | تجارب غير حساسة لبعض الموديلات | حدود، وبعض بيانات المجاني قد تستخدم لتحسين المنتجات |
| Cloudflare Workers AI Free | تجارب صغيرة | حصة يومية بوحدة Neurons وليست رصيدًا غير محدود |
| نموذج مفتوح محلي | اختبارات لاحقة | تكلفة GPU والتشغيل علينا |

## هيكل المستودع

```text
chatflex/
├── apps/
│   ├── customer_app/          # Flutter: Android / iOS / Web preview
│   └── admin_console/         # Flutter Web للإدارة
├── packages/
│   ├── design_system/         # الألوان، الخط، المكونات، الحالات
│   ├── api_client/            # عميل Dart مولّد من OpenAPI
│   └── shared_models/         # DTOs وEnums المشتركة
├── services/
│   └── api/                   # Laravel modular monolith
├── contracts/
│   └── openapi.yaml           # عقد API الرسمي
├── infra/
│   ├── docker/
│   └── environments/          # dev / staging / production
├── docs/
│   ├── adr/                   # Architecture Decision Records
│   ├── runbooks/              # الاستجابة للأعطال والتسويات
│   └── product/               # القرارات والتدفقات
└── tests/
    └── e2e/                   # الرحلات الحرجة من التطبيق للخادم
```

## معمارية Laravel

تطبيق واحد منظم إلى Domains، وليس مجموعة خدمات مستقلة:

```text
Domains/
├── Identity
├── Conversations
├── Attachments
├── ModelCatalog
├── AiExecution
├── Wallet
├── Billing
├── Payments
├── Markets
├── Admin
└── Audit
```

### قواعد الكود

- `Money` و`Currency` و`Units` تكون Value Objects، لا أرقامًا متناثرة.
- كل موصل AI أو دفع ينفذ Interface موحدًا.
- كل عملية مالية داخل Database Transaction.
- كل طلب خارجي مهم يحمل `idempotency_key` و`correlation_id`.
- الأسعار وسعر الصرف تحفظ كـsnapshots وقت العملية.
- لا تخزن استجابة المزوّد الخام بلا سياسة؛ نستخرج المطلوب ونحمي المحتوى.
- لا نضع API keys داخل Flutter أبدًا.

## معمارية Flutter

Feature-first وليست مجلدات ضخمة حسب نوع الملف:

```text
lib/
├── app/
├── core/
│   ├── networking/
│   ├── storage/
│   ├── analytics/
│   └── errors/
├── design_system/
└── features/
    ├── auth/
    ├── chat/
    ├── model_picker/
    ├── media/
    ├── image_edit/
    ├── wallet/
    ├── payments/
    ├── history/
    └── settings/
```

الاختيار الافتراضي: Riverpod للحالة، go_router للتنقل، Dio للشبكة، Freezed/JSON serialization للنماذج. نثبت إصدارات الحزم بعد مراجعتها وقت بدء المشروع.

## محرك الذكاء الاصطناعي

```text
User request
  → Capability detector
  → Model catalog + market availability
  → Cost estimator
  → Quote / wallet hold
  → Routing policy
  → Provider connector
  → Provider attempt
  → Normalized result
  → Actual-cost reconciliation
  → Ledger debit or hold release
```

### الموصل الموحد

كل مزوّد يدعم ما يستطيع فقط:

- `sendText()`
- `analyzeImage()`
- `editImage()`
- `getJobStatus()` عند توفرها
- `cancelJob()` عند توفرها
- `estimateCost()`
- `normalizeUsage()`

نخزن قدرات الموديل في الكتالوج ولا نفترض أن كل مزوّد يدعم كل وظيفة.

## محاسبة tokens والتكلفة

```text
provider_cost =
  input_tokens  × input_rate
  + output_tokens × output_rate
  + image_input_cost
  + image_output_cost
  + billable_retry_cost

local_cost = provider_cost × exchange_rate_snapshot

customer_quote = ceil(
  (local_cost + payment_fee_allocation + risk_buffer)
  / value_per_unit
)
```

قبل المهمة المكلفة نحجز الوحدات. بعد النجاح نثبت الخصم حسب السياسة والسقف الموافق عليه؛ عند الفشل نحرر الحجز، مع تسجيل تكلفة المنصة حتى لو لم نخصم من الزبون.

## مسؤوليات الفريق

### Senior/Lead

- المعمارية وADRs وعقد API.
- Wallet، Ledger، الدفع، webhooks، idempotency.
- موصلات AI وسياسة الخصوصية والتوجيه.
- Threat model والأذونات والأسرار.
- مراجعة migrations، الأداء، والتسويات المالية.
- مراجعة PRs الحرجة وإدارة الحوادث.

### Senior Flutter

- بنية التطبيق، design system، navigation، offline/resume.
- رفع الملفات، streaming، image comparison، وحالات لوحة المفاتيح.
- اختبارات Widget/Golden/E2E وأداء الأجهزة الضعيفة.

### Junior Flutter

- تنفيذ الشاشات من المكونات المعتمدة.
- حالات loading/empty/error والوصول accessibility.
- اختبارات widgets والـfixtures والتوثيق.
- لا يغيّر auth أو payments أو wallet منفردًا.

### Junior Backend

- CRUD الإدارة، resources، seeders، التقارير غير المالية.
- اختبارات HTTP وfactories والتوثيق.
- موصلات تجريبية تحت Pair Review.
- لا يدمج كودًا ماليًا أو أمنيًا دون مراجعة Senior.

### QA/Product

- Test cases مبنية على الرحلات لا الشاشات فقط.
- فحص العربية وRTL والعملات والصور الطويلة.
- قبول النتائج ومتابعة شكاوى الجودة.

## سياسة المراجعة

- PR صغير، له وصف واختبار ودليل بصري عند تغيير UI.
- موافقة Senior واحدة للكود العادي.
- موافقتان لتغييرات Wallet/Payment/Auth/Privacy/Provider routing.
- migration مالية لا تعدّل بعد وصولها للإنتاج؛ نصدر migration تصحيحية.
- ممنوع merge إذا فشل unit/integration/widget/contract checks.

## بيئات التشغيل

| البيئة | البيانات | مزود AI | الدفع |
|---|---|---|---|
| Local | Fixtures | Mock فقط افتراضيًا | Mock connector |
| CI | بيانات صناعية | Contract mocks | Webhook fixtures |
| Staging | حسابات اختبار | مفاتيح منفصلة وحدود قليلة | Sandbox إن توفر |
| Production | بيانات فعلية | حسابات شركة | موصل متعاقد ومراقب |

لا تشترك أي بيئتين في مفاتيح أو قواعد بيانات أو buckets.

## المراحل

### 0. تأسيس هندسي

- Git، حماية الفروع، CODEOWNERS، CI، ADR template.
- OpenAPI أولي، error format، request IDs.
- Docker محلي لـPostgreSQL وRedis وobject storage.
- Definition of Done وsecurity checklist.

بوابة الانتقال: التطبيق والخادم يعملان محليًا، والـCI يختبرهما من الصفر.

### 1. المسار العمودي الأول

- مثال الفاتورة.
- حساب عرض.
- باقة ودفع Mock.
- Wallet + Ledger + Hold.
- تعديل صورة Mock طويل.
- النتيجة تظهر في الإدارة.

بوابة الانتقال: نجيب من السجل عن «دفع كم؟ اختار أي موديل؟ استلم شنو؟ وكلف المنصة كم؟».

### 2. المزوّدون الرسميون

- موصل نص/رؤية اقتصادي.
- موصل تعديل صور واحد.
- تتبع actual usage والتكلفة.
- fallback بموافقة المستخدم عند فرق السعر.
- eval dataset لفواتير عربية وصور هاتف ضعيفة.

بوابة الانتقال: جودة وتكلفة معلومتان، ولا توجد إعادة تنفيذ مدفوعة مجهولة.

### 3. الدفع الليبي التجريبي

- موصل دفع واحد فقط.
- نجاح/رفض/تعليق/إلغاء/استرداد.
- duplicate/late webhooks والتسوية.
- إيصال وprice snapshot.

بوابة الانتقال: 100 سيناريو دفع آلي + تسوية يومية بلا اختلاف غير مفسر.

### 4. Pilot محدود

- عدد مستخدمين محدود ودعوات.
- ميزانية يومية لكل مزوّد وkill switch.
- دعم يدوي وسجل أسباب التعويض.
- مراقبة إعادة الشراء والهامش.

بوابة الانتقال: هامش موجب، نجاح مهام ثابت، وإعادة شراء حقيقية.

## الاختبارات المطلوبة

- Unit: التسعير، Money، Wallet، routing، state machines.
- Integration: PostgreSQL، Redis، Storage، queues، webhooks.
- Contract: كل موصل AI/Payment ضد fixtures رسمية.
- Flutter Widget + Golden: العربية RTL والإنجليزية LTR، نهار/ليل، أحجام صغيرة وتكبير النص. رسائل الواجهة في ARB مشتركة تحت `packages/design_system/lib/l10n`؛ إعادة التوليد بواسطة `flutter gen-l10n` داخل الحزمة، واختبار تكافؤ المفاتيح والـplaceholders. لا تُترجم بيانات المستخدم تلقائيًا عند تبديل لغة الواجهة.
- E2E: الرحلات الثمانية الحرجة.
- Failure injection: timeout، duplicate، unknown provider status، offline success.
- Load: chat streaming، upload، queue lag، webhook bursts.
- Security: authorization، signed URLs، rate limits، secret scanning، dependency scanning.

## المراقبة

نفس `correlation_id` يربط:

`Flutter action → API request → execution job → provider attempt → result → ledger entry`

المؤشرات الأساسية:

- نجاح أول محاولة.
- latency حسب المزود والموديل.
- التكلفة الفعلية لكل نتيجة.
- holds العالقة.
- queue lag.
- webhooks غير المسواة.
- هامش المساهمة حسب السوق والباقة.

لا نسجل نصوص وصور المستخدمين في logs العادية.

## قرار الإدارة الداخلية

الافتراضي في هذه الخطة Flutter Web للإدارة التزامًا بالتقنية المختارة. لتقليل وقت وتكلفة CRUD، يمكن لاحقًا اعتماد Laravel Filament للوحة الداخلية فقط، دون تغيير تطبيق الزبون أو API؛ هذا قرار توفير وليس تغييرًا في المنتج.

## أول يوم برمجة

1. إنشاء branch مستقل.
2. إنشاء monorepo والمجلدات والعقود.
3. تثبيت Flutter وLaravel بالإصدارات المستقرة وقتها.
4. تشغيل PostgreSQL/Redis/Storage محليًا.
5. إنشاء health endpoint وFlutter shell.
6. إنشاء Mock AI وMock Payment.
7. أول اختبار E2E يفشل عمدًا للمسار العمودي.
8. نبدأ بجعله ينجح خطوة خطوة، لا ببناء شاشات منفصلة.

