# تسليم العمل إلى Claude Code أو فريق آخر

## اقرأ أولًا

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

- لا تغيّر Flutter/Dart أو Laravel/PHP.
- حافظ على provider-neutral boundaries.
- Mock هو الافتراضي في local/CI.
- أي endpoint جديد يبدأ في `contracts/openapi.yaml` أو يُحدّث معه في نفس التغيير.
- لا تبنِ الموظف الذكي كـprompt واحد؛ طبّق permissions, approvals, budgets, audit.

## أول backlog هندسي

المسار المحلي الحالي هو `/Users/ayoubbelhaj/Code/chatflex`، والمستودع الخاص `ayoub6600/chatflex`. الشاشة `/invoice` مرتبطة بـ`POST /api/v1/demo/quotes` الذي يعيد تقديرًا ثابتًا بعد التحقق من الصورة. هذه ليست فوترة أو تنفيذًا لمهمة AI؛ أكمل بقية المسار من المحفظة إلى النتيجة والإدارة.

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

