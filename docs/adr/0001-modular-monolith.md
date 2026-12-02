# ADR-0001: Modular monolith first

Status: Accepted · 2026-12-02

نبدأ بخدمة Laravel واحدة منظمة حسب domains. هذا يقلل التعقيد التشغيلي ويحافظ على transactions واضحة للرصيد والدفع. لا تُستخرج خدمة مستقلة إلا بعد ظهور حد تنظيمي أو حمل مقاس، مع عقد وownership واضحين.

