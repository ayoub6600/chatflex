# ChatFlex agent instructions

Read this file before modifying the repository.

## Non-negotiable stack

- Customer and admin UI: Flutter + Dart only.
- Backend: Laravel + PHP only.
- Architecture: modular monolith until measured load or organizational boundaries justify extraction.
- Arabic RTL is a first-class product surface; English is secondary.

Do not introduce React, Next.js, Node backends, or a second server framework without an accepted ADR.

## Sources of truth

- Product/UX: `docs/CHATFLEX_PRODUCT_UX_PLAN_AR.md`
- Engineering plan: `docs/ENGINEERING_EXECUTION_PLAN_AR.md`
- Current reality: `docs/STATUS.md`
- API: `contracts/openapi.yaml` and `services/api/routes/api.php`
- Design tokens: `packages/design_system/lib/src/chatflex_theme.dart`

## Safety and product boundaries

- Never put provider secrets in Flutter or commit `.env` files.
- Never rotate accounts, scrape leaked keys, or bypass provider quotas to claim “free tokens”.
- Local and CI default to the Mock AI provider.
- WhatsApp must use an official Business integration. Never automate a personal WhatsApp account.
- Outbound calls/messages require explicit consent, quiet hours, opt-out, rate limits, and an audit log.
- Agent tools are deny-by-default. Destructive or external actions require explicit user approval.
- Do not edit DNS or deploy to production without the exact FQDN, access method, and rollback target.

## Definition of done

1. Code is formatted and static analysis is clean.
2. Relevant tests pass.
3. The API contract and status docs match behavioral changes.
4. UI changes cover Arabic RTL, loading, empty, error, and accessibility states.
5. Financial, auth, privacy, provider-routing, or agent-permission changes receive senior review.

Run `make check` before handoff.

