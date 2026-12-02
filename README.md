# ChatFlex · تشات فليكس

منصة عربية للذكاء الاصطناعي تجمع الدردشة، الرؤية، تعديل الصور، المحادثة الصوتية، والموظفين الوكلاء في تجربة واحدة بسيطة ومحترفة.

## الحالة الحالية

هذه بداية هندسية قابلة للتشغيل، وليست ادعاءً بأن المنتج مكتمل:

- تطبيق العميل بـFlutter/Dart: دردشة، مرفقات، شاشة صوتية، ومعاينة الموظف الذكي.
- لوحة المالك بـFlutter Web/macOS.
- Design System بنظامي **Carbon Orange** الليلي و**Warm Carbon Orange** النهاري.
- Laravel/PHP API بإصدار `/api/v1`، عقد provider-neutral، وMock Provider بلا تكلفة.
- اختبارات Flutter وLaravel وعقد OpenAPI أولي.
- لا توجد مفاتيح AI، مدفوعات، واتساب، مكالمات، أو نشر إنتاجي مفعّل حتى الآن.

## بنية المستودع

```text
apps/customer_app       Flutter: iOS / Android / Web / macOS / Windows
apps/admin_console      Flutter: لوحة المالك Web / macOS
packages/design_system  الهوية والثيمات والمكونات
packages/shared_models  النماذج المشتركة
packages/api_client     عميل API typed
services/api            Laravel modular monolith
contracts/openapi.yaml  عقد API
docs                    المنتج، المعمارية، الحالة، والتسليم
```

## التشغيل المحلي

المتطلبات: Flutter 3.47+، Dart 3.13+، PHP 8.3+، وComposer 2.8+.

```bash
make bootstrap
make check
make run-api
make run-customer
```

الخادم المحلي: `http://127.0.0.1:8000`، وفحصه: `GET /api/v1/health`.

لتشغيل واجهة macOS محليًا: `cd apps/customer_app && flutter run -d macos`. لنسخة Windows افتح المشروع على جهاز Windows مجهز بمتطلبات Flutter ثم شغّل `flutter run -d windows`؛ لم يُختبر Windows في هذه البيئة. للتشغيل على الويب استخدم `flutter run -d chrome`. تسجيل الدخول على الويب غير مفعّل بعد.

عند بناء إصدار غير محلي، حدد عنوان Laravel الموثوق عبر `--dart-define=CHATFLEX_API_URL=https://...`؛ لا تحوي إصدارات release عنوان localhost افتراضيًا. تشغيل `flutter build` وحده لا يعني أن الحزمة موقعة أو جاهزة للنشر.

لتجربة الفاتورة على الويب لأول مرة، أنشئ ملف `.env` من `.env.example` في `services/api`، ثم شغّل `php artisan key:generate` وأنشئ `database/database.sqlite` وشغّل `php artisan migrate`. شغّل الخادم والتطبيق، ثم اختر «اشرحلي صورة». عند الموافقة تُخصم وحدات من رصيد محلي مشترك تجريبي، وتظهر نتيجة وسجل تجريبيان؛ لا تُحلّل الصورة ولا تُرسل لمزوّد AI. شغّل لوحة الإدارة بـ`make run-admin` لرؤية العمليات. يمكن تغيير عنوان الخادم بـ`--dart-define=CHATFLEX_API_URL=...` عند تشغيل Flutter؛ يحتاج محاكي Android عنوانًا يصل إلى جهاز المضيف.

ابدأ من [docs/STATUS.md](docs/STATUS.md)، ثم [docs/CLAUDE_CODE_HANDOFF.md](docs/CLAUDE_CODE_HANDOFF.md) عند تسليم المشروع إلى أداة أو مطور آخر.

