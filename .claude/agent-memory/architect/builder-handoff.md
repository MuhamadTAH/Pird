---
name: builder-handoff
description: What each of the builder agents (store-builder, bot-builder, dubbing-engineer, ai-gateway-builder) needs to do next, called out at monorepo init time.
metadata:
  type: project
---

After monorepo init, the service folders are scaffolded (README.md, .env.example, .env) but contain no code yet. The next thing each builder agent needs to do is create its service's actual project files. The following are things they should NOT have to re-derive:

1. **Env var names are fixed.** Use `STORE_URL`, `STOREFRONT_URL`, `DUBBING_URL`, `AI_GATEWAY_URL`, `TTS_SERVICE_URL`, `CHATWOOT_URL` for cross-service URLs. Use `DATABASE_URL`, `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_ANON_KEY` for DB connections. Do not invent new naming — the `.env.example` in each folder is the contract.

2. **AI provider keys live ONLY in the AI Gateway.** Even if a builder agent is tempted to call Claude/Gemini/MiniMax directly because it would be simpler, they must call `AI_GATEWAY_URL` instead. The `ai-gateway` skill is the contract reference.

3. **Tables are already designed.** The canonical schema at `D:\Pird\architecture\schema.sql` lists every column, every enum, and every RLS policy. A builder agent adding a service that needs a new table should add a numbered migration under `D:\Pird\architecture\migrations\` AND update `schema.sql` to keep the snapshot in sync. Medusa's tables (`products`, `orders`, `customers`) are NOT in our migrations — Medusa's migrator owns them.

4. **Service-to-service auth.** Every service checks the `x-internal-key` header matching the `INTERNAL_API_KEY` shared secret value. 

5. **Two-domain split is enforced at deploy time**, not at code time. The code uses the same env vars in dev and prod. The reverse proxy / DNS is what puts storefront on `mysite.com` and operations on `studio.mysite.com`. See the `deployment` skill.

6. **The dubbing service's chunking model is already in the schema.** `dubbing_jobs` and `dubbing_chunks` with statuses and indexes — no need to redesign.
