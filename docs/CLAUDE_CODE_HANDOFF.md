# تسليم العمل إلى Claude Code أو فريق آخر

## اقرأ أولًا

لربط أنظمة الشركات، اقرأ `docs/COMPANY_SYSTEMS_CONVERSATION_AR.md`: يبدأ التدفق من المحادثة، ويحتاج موافقة وصلاحيات قراءة فقط، ولا تفترض نوع قاعدة بيانات أبوغريس أو وجود تكامل يعمل.

تطبيق العميل يحتوي مشاريع Flutter لـiOS وAndroid وmacOS وWindows والويب. Windows مُهيأ لكن لم يُبن أو يُختبر على Windows؛ macOS بُني محليًا فقط، ولا توجد حزمة موقعة للإطلاق. الويب لا يدعم مصادقة المستخدم بعد. لا تصف النماذج الصوتية أو ربط المنظومة كتكامل حقيقي قبل إنجازها.

`AGENTS.md` في جذر المستودع، ثم `docs/STATUS.md`. لا تفترض أن mock screens أو أرقام الإدارة متصلة بخدمات فعلية.

## تشغيل سريع

```bash
make bootstrap
make check
make run-api
```

في نافذة ثانية:

```bash
make run-customer
```

## القيود المعمارية

المصادقة الحالية: Laravel Sanctum لتوكنات الهاتف مع انتهاء بعد 30 يومًا؛ Flutter يحفظها في التخزين الآمن، وتسجيل الويب متوقف حتى إعداد مصادقة الجلسات المناسبة. مسارات المحادثات تتطلب مستخدمًا وتفلتر بالمالك، والمساعد Mock. Google/Apple غير موصولين: يلزم إعداد حسابات المزوّدين ومعرّفات التطبيق والتحقق من هوية المزوّد وربط الحسابات بعد مراجعة أمنية. التحقق من البريد واسترداد كلمة المرور والتدقيق الأمني مطلوبة قبل الإطلاق. الصور التجريبية والرصيد التجريبي لا تتبع حساب المستخدم حاليًا.

- لا تغيّر Flutter/Dart أو Laravel/PHP.
- حافظ على provider-neutral boundaries.
- Mock هو الافتراضي في local/CI.
- أي endpoint جديد يبدأ في `contracts/openapi.yaml` أو يُحدّث معه في نفس التغيير.
- لا تبنِ الموظف الذكي كـprompt واحد؛ طبّق permissions, approvals, budgets, audit.

## أول backlog هندسي

المسار المحلي الحالي هو `/Users/ayoubbelhaj/Code/chatflex`، والمستودع الخاص `ayoub6600/chatflex`. الشاشة `/invoice` مرتبطة بـ`POST /api/v1/demo/quotes` و`POST /api/v1/demo/invoices`؛ تعرض تقديرًا ونتيجة وهمية وتخصم وحدتين من محفظة محلية مشتركة مع idempotency. لوحة الإدارة تعرض السجل. لا تخزن الصورة، ولا يوجد تحليل AI أو مصادقة أو حجز/تحرير؛ جميع demo endpoints مقصورة على local/testing. أكمل المحفظة متعددة المستخدمين والـledger والموافقات قبل الإنتاج.

1. Conversation/message persistence مع migrations وrepositories.
2. Endpoint لإرسال رسالة Mock يدعم idempotency/correlation IDs.
3. Flutter chat state بـRiverpod مع loading/streaming/error/retry.
4. Attachment upload abstraction وlocal storage adapter.
5. Wallet/Ledger value objects وvertical slice الفاتورة.
6. Admin view للعملية والتكلفة.
7. CI على formatting/analyze/tests/OpenAPI validation.

## لا تبدأ الآن

- مزودات متعددة في نفس الوقت.
- دفع حقيقي قبل ledger واختبارات idempotency.
- مكالمات أو واتساب دون التكامل الرسمي والموافقات.
- نشر production قبل staging وrollback.

