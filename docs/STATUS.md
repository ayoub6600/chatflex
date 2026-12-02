# الحالة الحالية — 2026-12-02

المستودع الأصلي الآمن: `git@github.com:ayoub6600/chatflex.git` (خاص). نسخة العمل المحلية: `/Users/ayoubbelhaj/Code/chatflex` خارج iCloud. لا تُحفظ المفاتيح أو مجلدات التبعيات في Git.

## مكتمل كأساس

| الجزء | الحالة | الملاحظات |
|---|---|---|
| Flutter customer shell | يعمل | دردشة، مرفقات، voice preview، agent preview |
| Flutter admin shell | يعمل | KPIs وإجراءات الإدارة ببيانات عرض |
| Design system | يعمل | ثيمان، ألوان، mark code-native وSVG |
| Laravel API v1 | يعمل | health وmodel catalog |
| AI abstraction | يعمل | Interface + Mock Provider فقط |
| تقدير تجريبي للفواتير | موصول من Flutter إلى API | رفع صورة وسؤال، يعيد تقدير وحدتين؛ local/testing فقط ولا يخزن الصورة |
| رحلة فاتورة تجريبية | تعمل محليًا | موافقة، خصم تجريبي ذري، نتيجة وهمية، وسجل في الإدارة؛ الطلب المعاد بالمفتاح نفسه لا يخصم مرتين |
| Typed Dart client | يعمل | health وmodel catalog |
| Tests | ناجحة | Flutter packages/apps + Laravel |
| OpenAPI | أولي | يغطي endpoints الحالية |

## غير موصول بعد

- تسجيل الدخول والمستخدمون.
- قاعدة بيانات محادثات ورسائل.
- streaming ورفع الملفات والتخزين.
- مزوّد AI رسمي ومفاتيح production.
- Wallet/Ledger والدفع الحقيقي، والحجز والتحرير للمهمات طويلة المدة.
- WebRTC الصوتي وRealtime sessions.
- WhatsApp Business أو مزود Telephony.
- MCP host وتطبيق سطح المكتب الآمن.
- CI/CD وstaging وproduction.
- DNS والسب دومين؛ اسم الدومين وبيانات السيرفر غير متوفرة.

## الخطوة التالية الموصى بها

الخطوة التالية: مصادقة المستخدم وعزل بياناته، ثم Wallet/Ledger حقيقي بوحدات وعمليات حجز وتحرير وتدقيق واختبارات تنافسية قبل ربط أي دفع أو مزود مدفوع. الرصيد الحالي مشترك محلي تجريبي، ولا يصلح للإنتاج.

بعد نجاحه نربط مزوّد نص/رؤية رسمي واحد خلف نفس `AiProvider`، مع budget limits وtelemetry.

## ملاحظة بيئة التطوير

مجلد Documents كان يحتوي ملفات iCloud `dataless` علّقت Composer. تم إعادة تنزيل Laravel في cache معزول واستبدال scaffold المتأثر. إذا تكرر ذلك، أبقِ المشروع محمّلًا محليًا أو انقله إلى مجلد غير مُحسّن بواسطة iCloud قبل CI أو builds الطويلة.

