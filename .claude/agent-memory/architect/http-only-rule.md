---
name: http-only-rule
description: Pird's hardest cross-cutting rule — services never import each other's code, only HTTP via env-var URLs. Codified in CONTRIBUTING.md.
metadata:
  type: feedback
---

Services in Pird NEVER import each other's code directly. They talk only over HTTP using URLs from environment variables (`STORE_URL`, `STOREFRONT_URL`, `DUBBING_URL`, `AI_GATEWAY_URL`, `TTS_SERVICE_URL`, `CHATWOOT_URL`).

**Why:** This is what makes it possible to move any single service to its own server/domain later by changing one env var, with zero code changes.

**How to apply:**
- When reviewing any cross-service code, the first check is: is this an import that crosses service folders, or an HTTP call? If it's an import, stop and propose the HTTP-based alternative.
- Each service has its own runtime (Node, Python) — the only thing tying them together is the HTTP contract. Don't let anyone introduce shared utility code imports.
- Dubbing and Comment Bot are public-facing under `studio.mysite.com/api/dub` and `studio.mysite.com/webhooks/comments`. AI Gateway, Bot Bridge, and TTS Service are fully private.
