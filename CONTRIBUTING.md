# Contributing to Pird

Pird is one monorepo with four independently deployed services that share a
single Supabase Postgres database. Everything below is about keeping that
shape intact so any service can be split off to its own domain later with
zero code changes.

## 1. The One Hard Rule: HTTP Only Between Services

Services NEVER import each other's code directly. They talk only over HTTP,
using URLs from environment variables.

```javascript
// ❌ NEVER
import { dubVideo } from '../dubbing/pipeline'

// ✅ ALWAYS
const res = await fetch(process.env.DUBBING_URL + '/api/dub', {
  method: 'POST',
  body: JSON.stringify({ videoUrl })
})
```

This is what makes it possible to move any single service to its own
server/domain later by changing one env var, with zero code changes.
Never hardcode `localhost:PORT` anywhere — always `process.env.<SERVICE>_URL`.

## 2. Standard Service URL Env Vars

| Var | Used by |
|---|---|
| `STORE_URL` | The Medusa backend (`mysite.com/api`) |
| `STOREFRONT_URL` | The Next.js storefront (`mysite.com`) |
| `DUBBING_URL` | The dubbing pipeline (`studio.mysite.com/api/dub`) |
| `AI_GATEWAY_URL` | Internal AI gateway (no public domain) |
| `TTS_SERVICE_URL` | Internal Chatterbox TTS (no public domain) |
| `CHATWOOT_URL` | The Chatwoot Docker container (`studio.mysite.com/chat`) |

## 3. The Two-Domain Split

- **`mysite.com`** — customer-facing storefront only. Must stay fast and polished. Nothing experimental goes here.
- **`studio.mysite.com`** — operations side: Chatwoot inbox (`/chat`), comment webhook (`/webhooks/comments`), dubbing upload/processing (`/api/dub`). Only you and paying dubbing clients see this.

Internal services (`ai-gateway`, `bot-bridge`, `tts-service`) are fully private and accessible only via Railway private networking.

## 4. The Services and Their Folders

The repository uses a split structure with `/store` for store elements and `/studio` for all operational and helper services:

| Folder | Service | Language | Deploys to |
|---|---|---|---|
| `store/backend` | Medusa.js Backend | Node.js (TypeScript) | `mysite.com/api` |
| `store/storefront` | Next.js Storefront | Node.js (TypeScript) | `mysite.com` |
| `studio/ai-gateway` | AI Gateway (Shared brain) | Node.js (Express) | internal only |
| `studio/dubbing` | Video Dubbing Pipeline | Python (FastAPI) | `studio.mysite.com/api/dub` |
| `studio/bot-bridge` | Chatwoot DM Webhook Bridge | Node.js (Express) | internal only |
| `studio/comment-bot` | Meta Public Comment Bot | Node.js (Express) | `studio.mysite.com/webhooks/comments` |
| `studio/tts-service` | Chatterbox TTS Inference | Python (FastAPI) | internal only |
| `studio/chatwoot` | Dockerized Inbox (Native DMs) | Chatwoot image | `studio.mysite.com/chat` |

## 5. AI Gateway Is the Only Door to AI Providers

No service calls Anthropic, Gemini, or MiniMax directly. All AI calls go through `AI_GATEWAY_URL` using `/ai/...` endpoints (e.g., `/ai/chat`, `/ai/translate`, `/ai/transcribe`, `/ai/tts`). This is what lets you swap providers project-wide by editing one service. See the `ai-gateway` skill for the request/response contract.

## 6. Shared Database (Supabase)

One Supabase project. Each service owns its own tables but all share the same Postgres instance.

| Table area | Owned by |
|---|---|
| `products`, `orders`, `customers` (Medusa's schema) | Store (own Postgres instance) |
| `conversations`, `bot_logs` | Bot Bridge |
| `dubbing_jobs`, `dubbing_chunks` | Dubbing |
| `ai_requests` / `ai_usage_logs` (cost/usage log) | AI Gateway |
| `comment_log` | Comment Bot |
| `api_keys` | Dubbing (Clients auth) |
| `service_health` | Shared (ops) |

If you need new tables: add a migration in `/architecture/migrations/`, add RLS policies, and update the ownership list above and in `/architecture/schema.sql`.

## 7. Per-Service Convention (non-negotiable)

Every service folder must contain:
- `README.md` — what the service is, how to run it locally, which env vars it needs
- `.env.example` — every required var with a placeholder value (never real secrets)
- `.env` — real secrets, gitignored, never committed

If a new service is created and is missing either file, that is a bug — fix it immediately.

## 8. When Adding a New Feature

1. Does it belong in an existing service, or is it genuinely a new service? Default to existing unless it has its own deployment lifecycle.
2. Does it need AI? → call the AI Gateway `/ai/...` endpoints, don't call providers directly.
3. Does it need new tables? → add a migration in `/architecture/migrations/`, add RLS policies, update the table-ownership list above.
4. Does it cross a service boundary? → HTTP + env var, never a direct import.
5. New service? → it needs its own README.md, .env.example, and an entry in the services table above and in the `deployment` skill.

## 9. Future-Splitting Checklist

If any service ever needs to become its own product on its own domain:
- [ ] Confirm it has zero direct imports from other services (grep for relative imports crossing service folders)
- [ ] Confirm its `.env.example` is complete enough to deploy standalone
- [ ] Deploy it to the new location, update its `_URL` env var in the other services
- [ ] No other code changes should be required — if they are, that's a violation of the HTTP-only rule that should be fixed first

## 10. Related Skills

- **`project-architecture`** — the master reference for service boundaries, the two-domain split, the database ownership list, and the HTTP-only rule.
- **`deployment`** — Railway project layout, reverse proxy, environment promotion, Chatwoot Docker setup.
- **`ai-gateway`** — the request/response contract every other service uses to reach AI providers.
- **`security-engineering`** — RLS policy patterns, IDOR/access control tests, secret handling.
