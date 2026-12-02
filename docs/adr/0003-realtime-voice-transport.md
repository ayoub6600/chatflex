# ADR-0003: WebRTC for realtime client voice

Status: Accepted for implementation · 2026-12-02

يستخدم عميل Flutter WebRTC للصوت المباشر، بينما ينشئ Laravel جلسة قصيرة العمر ويحتفظ بالمفتاح الدائم. WebSocket يظل لمسارات server-to-server، وSIP للاتصال الهاتفي. شاشة الصوت الحالية visual mock فقط.

