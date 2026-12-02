# الدومين والنشر

## الهدف

الاسم المطلوب هو `chatflex.<original-domain>` على السيرفر الحالي الذي ذكر المالك أن الدومين ينتهي تقريبًا في 2029. لا يوجد في المستودع أو إعداد SSH الحالي ما يثبت اسم الدومين أو تاريخ الانتهاء، لذلك لم يتم تخمينه أو تعديل DNS.

## المعلومات المطلوبة قبل التنفيذ

- اسم الدومين الكامل الأصلي.
- مزود DNS وطريقة الوصول، أو صلاحية إنشاء سجل subdomain.
- Host/IP وSSH user وطريقة المصادقة.
- نوع السيرفر: Nginx/Apache ولوحة التحكم إن وجدت.
- مسارات document roots وإصدار PHP وقاعدة البيانات وRedis.
- هل المطلوب `chatflex.domain.com` للواجهة و`api.chatflex.domain.com` للـAPI، أم مسار واحد خلف reverse proxy.

## التصميم الموصى به

```text
chatflex.domain.com       Flutter Web static build
api.chatflex.domain.com   Laravel public/ behind Nginx + PHP-FPM
```

يمكن استخدام `/api` على نفس المضيف إن كانت إدارة CORS/cookies أبسط، لكن الفصل يسهّل scaling والسياسات.

## Runbook مختصر

1. إنشاء staging أولًا.
2. بناء Flutter Web مع API base URL مخصص للبيئة.
3. نشر Laravel في release directory وتشغيل migrations بـ`--force` بعد backup.
4. ربط `current` symlink وتفعيل queues/scheduler.
5. إنشاء DNS A/AAAA أو CNAME بقيمة TTL منخفضة.
6. إصدار TLS وتجربة health، login، upload، وrollback.
7. رفع TTL بعد الاستقرار ومراقبة الأخطاء والتكلفة.

لا يتم تخزين مفاتيح الإنتاج في Git. تُحقن من secret manager أو إعدادات السيرفر.

