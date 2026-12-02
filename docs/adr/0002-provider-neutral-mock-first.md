# ADR-0002: Provider-neutral and mock-first AI

Status: Accepted · 2026-12-02

تتعامل طبقات المنتج مع `AiProvider` ونماذج نتائج موحدة. local وCI يستخدمان Mock Provider. المزود الفعلي يُضاف عبر adapter مع حدود تكلفة وtimeouts وtelemetry، ولا تصل مفاتيحه إلى Flutter.

