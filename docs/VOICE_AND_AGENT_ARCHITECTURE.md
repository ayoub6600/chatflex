# معمارية الصوت والموظف الذكي

## الصوت المباشر

المسار المخطط:

```text
Flutter client
  → Laravel creates/authorizes a short-lived realtime session
  → Flutter connects to the realtime provider using WebRTC
  ↔ audio events, interruption, transcripts, tool requests
  → Laravel executes approved server tools and records audit events
```

- المفتاح الدائم يبقى في Laravel ولا يدخل تطبيق Flutter.
- WebRTC هو الاختيار للعميل؛ WebSocket مناسب لاتصالات الخادم، وSIP لمسار الهاتف لاحقًا.
- طبقة `RealtimeSessionBroker` ستفصل Flutter عن تفاصيل المزود.
- نسجل metadata والتكلفة والحالات، لا نسجل الصوت الخام افتراضيًا.
- شاشة الصوت الحالية Mock بصري فقط ولا تفتح ميكروفونًا أو شبكة.

المراجع الرسمية: [OpenAI audio and voice guide](https://developers.openai.com/api/docs/guides/audio)، [WebRTC guide](https://developers.openai.com/api/docs/guides/voice-webrtc?voice-api=realtime)، و[Realtime/Live guide](https://developers.openai.com/api/docs/guides/live).

## الموظف الذكي

كل موظف يملك:

- هدفًا وتعليمات وحدودًا.
- مالكًا وWorkspace واحدًا.
- ذاكرة قصيرة وطويلة بسياسات احتفاظ.
- أدوات scopes محددة.
- جدول عمل وساعات هدوء ومنطقة زمنية.
- ميزانية يومية/شهرية.
- سياسة موافقة: تلقائي، يحتاج موافقة، أو ممنوع.
- Activity log قابل للتدقيق والإيقاف الفوري.

### مستويات التنفيذ

1. **اقتراح فقط**: يكتب مسودة أو تذكيرًا داخل التطبيق.
2. **بموافقة**: ينشئ إجراءً وينتظر زر موافقة المستخدم.
3. **تلقائي محدود**: ينفذ إجراءات منخفضة المخاطر ضمن quota ووقت محدد.

لا ينتقل أي إجراء إلى مستوى أعلى بمجرد “التعلم”. التغيير قرار صريح من المالك.

## واتساب والمكالمات

- واتساب عبر WhatsApp Business Platform أو شريك رسمي فقط.
- المكالمات عبر مزود Telephony رسمي، ثم SIP/Realtime عند ملاءمة البلد.
- يلزم consent موثق، تعريف أن المتحدث AI، quiet hours، do-not-call، opt-out، rate limit، وتسجيل سبب الاتصال.
- رقم الهاتف سر شخصي؛ يُشفّر، ويُعرض جزئيًا، ولا يدخل prompts بلا ضرورة.

## MCP وتطبيق سطح المكتب

تطبيق سطح المكتب يشغّل Local Tool Host:

```text
Agent planner → permission broker → MCP/tool adapter → local action
                         ↓
                    audit + approval
```

- deny-by-default؛ لا وصول كامل للقرص أو shell.
- لكل أداة schema، scope، timeout، output limit، وrisk class.
- الكتابة، الحذف، الإرسال، الشراء، أو نشر شيء خارج الجهاز تحتاج موافقة.
- النماذج المحلية اختيارية؛ “مجانية” في الترخيص لا تعني مجانية في الكهرباء/GPU والدعم.

