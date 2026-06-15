---
name: monorepo-init
description: Pird monorepo was initialized on 2026-06-14, and restructured on 2026-06-15 to split storefront/backend and organize backend tools under studio/.
metadata:
  type: project
---

Pird monorepo initialized and restructured.

**Why:** The on-disk layout matches the aligned Version B layout: storefront and Medusa backend are separated, and all operational services live under `studio/`.

**How to apply:** When the user or a builder agent asks where to put files, direct them to:

- Store backend: `store/backend/`
- Storefront: `store/storefront/`
- AI Gateway: `studio/ai-gateway/`
- Dubbing pipeline: `studio/dubbing/`
- Bot Bridge (DMs): `studio/bot-bridge/`
- Comment Bot (public): `studio/comment-bot/`
- TTS Service: `studio/tts-service/`
- Chatwoot config: `studio/chatwoot/`

No service code is implemented yet—the directories contain only environment templates, readmes, and docker-compose/schema snapshots.
