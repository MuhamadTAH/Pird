# Project Structure & Build Guide

**What this file is for:** this is the single master reference for the whole project — the store, the AI layer, the bot system, and the dubbing pipeline. Paste this file into every coding session with your AI dev (Minimax, GPT, Claude, etc.) so it knows where new code goes, how services talk to each other, and which rules are non-negotiable. Update this file whenever the structure changes — it is the source of truth, not the code comments.

---

## 1. Architecture at a Glance

Two public domains. Eight services. One shared database for new/custom data (Medusa and Chatwoot keep their own databases — see Section 5).

```
                         ┌────────────────────────┐
      customers ────────▶│  mysite.com             │
                         │  store/storefront       │  (Medusa Next.js storefront)
                         └────────────┬────────────┘
                                       │ HTTP
                         ┌────────────▼────────────┐
                         │  store/backend           │  Medusa API + custom
                         │  port 9000               │  /store/ai-chat route
                         └────────────┬────────────┘
                                       │ internal HTTP
                         ┌────────────▼────────────┐
                         │  ai-gateway  (INTERNAL)   │  ← the shared brain
                         │  /ai/chat /ai/translate   │     never publicly reachable
                         │  /ai/transcribe           │
                         └──┬──────────┬───────────┬┘
                            │          │           │
            you/clients ──▶ studio.mysite.com
                            │
                            ├─ /chat/*  ───────────▶ chatwoot (DM inbox)
                            │                          │ outgoing webhook (internal)
                            │                          ▼
                            │                       bot-bridge (INTERNAL) ──▶ ai-gateway
                            │
                            ├─ /webhooks/comments ──▶ comment-bot ──▶ ai-gateway
                            │                                     └─▶ Meta Graph API
                            │
                            └─ /api/dub/* ──────────▶ dubbing (Python/FastAPI)
                                                         ├─ Demucs (vocal separation)
                                                         ├─ ai-gateway /ai/transcribe (Gemini)
                                                         ├─ ai-gateway /ai/translate (Claude)
                                                         └─ tts-service (INTERNAL) or MiniMax
```

**Internal-only services** — Railway private networking, NO public URL, ever:
`ai-gateway`, `tts-service`, `bot-bridge`

**Public-facing services** — each gets a path on `studio.mysite.com`:
`chatwoot`, `comment-bot`, `dubbing`

**Fully public**: `store/storefront` on `mysite.com`

> Why this split matters: `ai-gateway` holds your Anthropic/Gemini keys and `tts-service` holds your TTS model. If either had a public URL, anyone on the internet could find it and burn through your API credits. Keeping them on Railway's private network means they're physically unreachable from outside — not just "protected by a password."

---

## 2. Repository Layout

One monorepo. Every service is its own folder with its own `package.json` / `requirements.txt`, `.env.example`, `Dockerfile`, and `README.md`. Nothing is shared by direct code import — only by HTTP calls and the shared database.

```
project-root/
├── store/
│   ├── backend/                 ← Medusa.js (clone medusajs/medusa-starter-default)
│   └── storefront/              ← Medusa's Next.js starter + AI chat widget
│
├── studio/
│   ├── ai-gateway/              ← NEW custom code (Node.js / Express)
│   ├── dubbing/                 ← NEW custom code (Python / FastAPI)
│   │                                borrows ffmpeg + TTS-provider patterns from pyvideotrans
│   ├── bot-bridge/               ← NEW custom code (Node.js / Express)
│   ├── comment-bot/               ← NEW custom code (Node.js / Express)
│   ├── tts-service/                ← wraps Chatterbox (Python / FastAPI)
│   └── chatwoot/                    ← docker-compose.yml only — official image, not forked
│
├── shared/
│   ├── db/                            ← SQL migrations for the custom Supabase tables
│   └── docs/                            ← system prompts, API contracts (kept in sync with code)
│
├── .gitignore                            ← must include every .env file, see Section 8
└── structure.md                            ← this file
```

### Where your existing open-source downloads go

| You already have... | Goes in... | What changes |
|---|---|---|
| Store platform (Medusa) | `store/backend/` + `store/storefront/` | Add `/store/ai-chat` route to backend; add chat widget to storefront |
| Chatwoot | `studio/chatwoot/docker-compose.yml` | Don't fork the source — run the official Docker image, configure via env vars |
| TTS dashboard (Chatterbox-based) | `studio/tts-service/` | Strip the dashboard UI entirely. Keep only the model + inference code. Wrap in a 1-endpoint FastAPI server (`POST /tts`) |
| Dubbing reference (pyvideotrans) | `studio/dubbing/` | Don't run it as-is. Lift its ffmpeg helper functions and TTS-provider abstraction pattern into your own FastAPI app — see Section 6 |

---

## 3. Service-by-Service Spec

### 3.1 `store/backend` — Medusa.js

- **Stack:** Node.js, Medusa v2
- **Port:** 9000
- **Database:** its own Postgres (Railway Postgres plugin — see Section 5, do *not* try to merge into Supabase)
- **Public:** yes, via `store/storefront` calling its API
- **New code you add:**
  - `src/api/store/ai-chat/route.ts` — receives `{ message, history }` from the storefront widget, forwards to `ai-gateway` with `context: "store-chat"`, returns the reply
  - `src/api/admin/ai-agent/route.ts` — same idea but `context: "store-admin"`, used by the admin chat UI (Section 4)
- **`.env` (partial):**
  ```
  DATABASE_URL=postgres://...           # Medusa's own DB
  JWT_SECRET=...
  COOKIE_SECRET=...
  STRIPE_API_KEY=...
  AI_GATEWAY_URL=http://ai-gateway.railway.internal:4000
  INTERNAL_API_KEY=...                  # shared secret, see Section 8
  ```

### 3.2 `store/storefront` — Next.js

- **Stack:** Node.js, Next.js (Medusa's official starter)
- **Domain:** `mysite.com`
- **New code you add:**
  - `components/AIChatWidget.tsx` — floating chat bubble, calls `store/backend`'s `/store/ai-chat`, never calls `ai-gateway` directly
- **`.env`:**
  ```
  NEXT_PUBLIC_MEDUSA_BACKEND_URL=https://mysite.com/api
  ```

### 3.3 `studio/ai-gateway` — the shared AI brain (INTERNAL ONLY)

- **Stack:** Node.js, Express (or Fastify)
- **Port:** 4000, Railway private networking only — no public domain
- **Holds:** `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`. No other service ever sees these keys.
- **Endpoints:** see Section 4 for full contract
- **`.env`:**
  ```
  ANTHROPIC_API_KEY=sk-ant-...
  GEMINI_API_KEY=...
  MEDUSA_ADMIN_URL=http://store-backend.railway.internal:9000
  MEDUSA_ADMIN_TOKEN=...
  SUPABASE_URL=...
  SUPABASE_SERVICE_KEY=...
  INTERNAL_API_KEY=...                  # every request must include this, see Section 8
  ```

### 3.4 `studio/chatwoot` — DM inbox (Telegram + Facebook + Instagram)

- **Stack:** official Chatwoot Docker image, Ruby on Rails (you do not write Rails code)
- **Path:** `studio.mysite.com/chat`
- **Database:** its own Postgres + Redis, run via the same `docker-compose.yml` (see Section 5 — do not point this at Supabase)
- **What you configure (no coding):**
  - Telegram channel: paste your `TELEGRAM_BOT_TOKEN` into Chatwoot's inbox settings — Chatwoot handles the webhook, secret-token verification, and message receiving itself
  - Facebook + Instagram channels: connect via Chatwoot's Facebook integration (OAuth flow in the UI) — also handled internally by Chatwoot
- **Outgoing webhook:** in Chatwoot settings, add a webhook pointing to `bot-bridge`'s **internal** URL, subscribed to the `message_created` event only

> This is the simplification from earlier in our planning: you do **not** need a separate Grammy.js Telegram bot. Chatwoot's built-in channel integrations replace that entirely. `bot-bridge` only has to react to *one* event type from *one* source (Chatwoot), regardless of which of the three platforms the message originally came from.

### 3.5 `studio/bot-bridge` — Chatwoot ↔ AI Gateway (INTERNAL ONLY)

- **Stack:** Node.js, Express
- **Port:** 4001, Railway private networking only
- **Single job:** receive Chatwoot's `message_created` webhook, decide whether to respond, call `ai-gateway`, post the reply back via Chatwoot's API
- **Logic:**
  ```
  1. Verify payload.message_type === "incoming"   (skip if it's the bot's own outgoing message — prevents reply loops)
  2. Verify payload.sender.type === "contact"       (skip if sent by a human agent — lets you take over manually)
  3. Fetch last ~10 messages in this conversation via Chatwoot API (for context)
  4. POST ai-gateway /ai/chat  { context: "telegram-fb-ig-dm", platform: payload.inbox.channel_type, message, history }
  5. POST back to Chatwoot:  /api/v1/accounts/:id/conversations/:id/messages  { content: reply }
  ```
- **`.env`:**
  ```
  CHATWOOT_URL=http://chatwoot.railway.internal:3000
  CHATWOOT_API_TOKEN=...
  AI_GATEWAY_URL=http://ai-gateway.railway.internal:4000
  INTERNAL_API_KEY=...
  ```

### 3.6 `studio/comment-bot` — Facebook/Instagram public comments

- **Stack:** Node.js, Express
- **Path:** `studio.mysite.com/webhooks/comments` (must be public — Meta sends webhooks here directly)
- **Why it's separate:** this is genuinely different infrastructure from DMs. Chatwoot (and every DM tool, including ManyChat) only handles direct messages — nothing handles public post/comment replies. This is its own small service, but it shares the same AI brain.
- **Logic:**
  ```
  1. On GET: respond to Meta's webhook verification challenge using FB_VERIFY_TOKEN
  2. On POST: verify X-Hub-Signature-256 header using FB_APP_SECRET — reject if it doesn't match
  3. For each new comment in the payload:
     a. POST ai-gateway /ai/chat  { context: "fb-ig-comment", platform: "facebook"|"instagram", message: comment.text }
     b. POST reply via Graph API:  /{comment_id}/comments  { message: reply }
     c. Log the action to the comment_log table (Section 5)
  ```
- **`.env`:**
  ```
  FB_PAGE_ACCESS_TOKEN=...
  FB_APP_SECRET=...
  FB_VERIFY_TOKEN=...                   # you choose this value, set it in Meta dashboard too
  AI_GATEWAY_URL=http://ai-gateway.railway.internal:4000
  INTERNAL_API_KEY=...
  SUPABASE_URL=...
  SUPABASE_SERVICE_KEY=...
  ```

### 3.7 `studio/dubbing` — the dubbing pipeline

- **Stack:** Python, FastAPI
- **Path:** `studio.mysite.com/api/dub` (public, but requires `x-api-key` header — see Section 8)
- **Full pipeline:** see Section 6 for the detailed step-by-step
- **`.env`:**
  ```
  AI_GATEWAY_URL=http://ai-gateway.railway.internal:4000
  INTERNAL_API_KEY=...
  TTS_SERVICE_URL=http://tts-service.railway.internal:8002
  TTS_PROVIDER=minimax                  # or "chatterbox" — swap without code changes
  MINIMAX_API_KEY=...
  R2_ACCESS_KEY_ID=...
  R2_SECRET_ACCESS_KEY=...
  R2_BUCKET=...
  R2_ENDPOINT=...
  SUPABASE_URL=...
  SUPABASE_SERVICE_KEY=...
  ```

### 3.8 `studio/tts-service` — self-hosted Chatterbox (INTERNAL ONLY)

- **Stack:** Python, FastAPI, needs GPU
- **Port:** 8002, Railway private networking only
- **Single endpoint:** `POST /tts { text, voice_id, language } → audio bytes`
- **Purpose:** a drop-in alternative TTS provider so `dubbing` can A/B test MiniMax vs. self-hosted Chatterbox by changing one env var (`TTS_PROVIDER`)
- **`.env`:**
  ```
  MODEL_PATH=/models/chatterbox
  INTERNAL_API_KEY=...
  ```

---

## 4. `ai-gateway` — Deep Dive

Every AI call in the entire project — store chat, admin agent, DM replies, comment replies, dubbing translation, dubbing transcription — goes through this one service. One place to swap models, one place to log costs, one place to update a system prompt.

### API Contract

```
POST /ai/chat
Headers: x-internal-key: <INTERNAL_API_KEY>
Body:
{
  "context":  "store-chat" | "store-admin" | "telegram-fb-ig-dm" | "fb-ig-comment",
  "platform": "web" | "telegram" | "facebook" | "instagram",
  "message":  "...",
  "history":  [{ "role": "user"|"assistant", "content": "..." }]   // optional
}
Response:
{
  "reply": "...",
  "actions_taken": [ ... ]   // only present for store-admin, see tool list below
}
```

```
POST /ai/translate
Body:
{
  "context": "dubbing-sorani-to-iraqi",
  "segments": [{ "start": 0.0, "end": 3.2, "text": "..." }],
  "source_lang": "ku",
  "target_lang": "ar-IQ"
}
Response:
{ "segments": [{ "start": 0.0, "end": 3.2, "text_translated": "..." }] }
```

```
POST /ai/transcribe
Body: { "audio_url": "...", "source_lang": "ku" }
Response: { "segments": [{ "start": 0.0, "end": 3.2, "text": "..." }] }
```

### System Prompt Registry (`studio/ai-gateway/prompts/`)

One file per context. Each is a `.md` or `.txt` file loaded at startup — editing a prompt never requires touching code.

| Context | File | Used by | Notes |
|---|---|---|---|
| `store-chat` | `store-chat.md` | store/backend | Includes product catalog + FAQ + policies, Arabic |
| `store-admin` | `store-admin.md` | store/backend (admin) | Includes tool definitions below |
| `telegram-fb-ig-dm` | `telegram-fb-ig-dm.md` | bot-bridge | Same product context, platform-aware tone |
| `fb-ig-comment` | `fb-ig-comment.md` | comment-bot | Short, public-facing, friendlier tone — assume strangers are reading |
| `dubbing-sorani-to-iraqi` | `dubbing-sorani-to-iraqi.md` | dubbing | Kurdish Sorani → Iraqi Arabic dialect, preserves tone/timing notes |

### Tools for `store-admin`

Each tool is one file in `studio/ai-gateway/tools/`, exporting `{ name, description, input_schema, handler }`. The handler calls the Medusa Admin API (verify exact endpoint paths against your Medusa v2 API reference when implementing — they vary by version).

| Tool | Calls (Medusa Admin API, verify paths) |
|---|---|
| `create_product` | `POST /admin/products` |
| `list_orders` | `GET /admin/orders` |
| `update_inventory` | `POST /admin/inventory-items/:id/location-levels/:location_id` |
| `create_discount` | `POST /admin/promotions` |
| `get_sales_report` | `GET /admin/orders` + aggregate in code |
| `write_description` | no API call — pure Claude generation, returns text |
| `process_refund` | `POST /admin/orders/:id/refunds` |

### Cost Logging

Every `/ai/*` call writes one row to Supabase `ai_requests` or `ai_usage_logs` — `service`, `context`, token counts, estimated cost. This is how you catch a runaway loop or an abused endpoint before it becomes a surprise bill.

---

## 5. Data Layer — Three Databases, Not One

Don't force everything into Supabase. Medusa and Chatwoot each expect to own their schema and run their own migrations — fighting that causes exactly the kind of "gap" this document is meant to prevent.

| Database | Used by | Hosting |
|---|---|---|
| **Medusa DB** | `store/backend` only | Railway Postgres plugin (separate instance) |
| **Chatwoot DB + Redis** | `chatwoot` only | Same `docker-compose.yml` as Chatwoot itself |
| **Supabase** | `ai-gateway`, `dubbing`, `comment-bot`, `bot-bridge` | Shared — this is the "custom" database for new tables |

### Custom tables (Supabase) — `shared/db/`

```sql
-- tracks every dubbing job end-to-end
create table dubbing_jobs (
  id uuid primary key default gen_random_uuid(),
  status text not null default 'pending',
  -- pending → separating → transcribing → translating → synthesizing → mixing → done | failed
  source_video_url text not null,
  result_video_url text,
  source_lang text default 'ku',
  target_lang text default 'ar-IQ',
  tts_provider text default 'minimax',
  error text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- every AI Gateway call, for cost tracking (ai_requests and ai_usage_logs are both supported)
create table ai_requests (
  id uuid primary key default gen_random_uuid(),
  calling_service text not null,                 -- 'store' | 'bots' | 'dubbing' | 'studio'
  provider text not null,
  model text not null,
  endpoint text null,
  input_tokens integer null,
  output_tokens integer null,
  cost_usd numeric null,
  latency_ms integer null,
  status text not null default 'ok',
  error_message text null,
  request_meta jsonb null,
  created_at timestamptz not null default now()
);

create table ai_usage_logs (
  id bigint generated always as identity primary key,
  service text not null,
  context text not null,
  platform text,
  input_tokens int,
  output_tokens int,
  estimated_cost_usd numeric(10,4),
  created_at timestamptz default now()
);

-- every comment-bot action, for review/audit
create table comment_log (
  id bigint generated always as identity primary key,
  platform text not null,          -- facebook | instagram
  comment_id text not null,
  post_id text,
  action text not null,            -- replied | hidden | ignored
  reply_text text,
  created_at timestamptz default now()
);

-- valid API keys for the dubbing service (your clients)
create table api_keys (
  id bigint generated always as identity primary key,
  key text not null unique,
  owner_label text,
  active boolean default true,
  created_at timestamptz default now()
);
```

Enable Row Level Security on all four tables. Since only backend services (using the `service_key`) ever touch these, the simplest correct policy is "deny all to anon/authenticated roles" — only the service key (which bypasses RLS) can read/write.

---

## 6. Dubbing Pipeline — Step by Step

This is the upgraded version from our earlier discussion, with the two fixes already built in: Demucs for audio separation, and sentence/pause-based chunking instead of fixed time windows.

```
1. Receive video (POST /api/dub with x-api-key)
   → write row to dubbing_jobs, status = "pending"

2. ffmpeg: extract full audio track  → audio.wav

3. Demucs (--two-stems=vocals):  audio.wav → vocals.wav + background.wav
   → status = "separating"

4. ai-gateway /ai/transcribe (Gemini, multimodal):
   send vocals.wav, source_lang = "ku"
   prompt asks for segments at NATURAL SENTENCE/PAUSE BOUNDARIES with timestamps,
   not fixed windows — returns [{ start, end, text }]
   → status = "transcribing"

5. ai-gateway /ai/translate (Claude):
   send segments, source_lang = "ku", target_lang = "ar-IQ"
   prompt: clean up rough Sorani transcript AND translate to Iraqi Arabic
   dialect in one pass, preserving per-segment timing intent
   → status = "translating"

6. For each translated segment:
   call tts-service or MiniMax (TTS_PROVIDER env var) → segment audio clip
   → status = "synthesizing"

7. Time-align each clip to its original [start, end] window
   (pyrubberband time-stretch if the TTS output is longer/shorter than the slot)

8. ffmpeg: concatenate aligned clips → new_vocals.wav
   ffmpeg: mix new_vocals.wav + background.wav → final_audio.wav
   → status = "mixing"

9. ffmpeg: mux final_audio.wav into the original video → result.mp4
   upload result.mp4 to Cloudflare R2 → result_video_url

10. status = "done"  (or "failed" + error message at any step above)
```

**Lip sync is intentionally not in this pipeline.** It's documented as Phase 4 (Section 7) — a conscious deferral, not a gap.

---

## 7. Build Order

Eight services is a lot — building all of them at once is how projects stall. This order builds dependencies first and gets you to a working product fastest, while Meta's app review (1–2 weeks) runs in the background.

### Phase 0 — Scaffold (few days)
- Create the monorepo structure from Section 2
- Every service: empty skeleton + `/health` endpoint + `.env.example` + `README.md`
- `.gitignore` covering every `.env` (Section 8)
- Push to GitHub immediately — this alone solves the "lost everything" problem

### Phase 1 — Foundation (week 1)
- `ai-gateway`: `/ai/chat` only, one prompt (`store-chat`)
- `store/backend` + `store/storefront`: Medusa running, AI chat widget wired up
- **Result:** a working store with an AI assistant customers can talk to

### Phase 2 — DM bots (weeks 1–2, parallel with Phase 1)
- `chatwoot`: docker-compose up, connect Telegram channel (instant, no review needed)
- `bot-bridge`: Chatwoot webhook → ai-gateway (`telegram-fb-ig-dm` context) → reply
- Submit Meta app review **now** for Facebook + Instagram channels — it runs in the background

### Phase 3 — Comments + Admin Agent (weeks 2–4)
- Once Meta review clears: connect FB/IG channels in Chatwoot
- `comment-bot`: comment webhook → ai-gateway (`fb-ig-comment`) → Graph API reply
- `ai-gateway`: add `store-admin` context + tools from Section 4 + simple admin chat UI

### Phase 4 — Dubbing v1 (weeks 4–6)
- `dubbing`: the full loop WITHOUT Demucs/chunking refinements first —
  extract audio → Gemini transcribe → Claude translate → MiniMax TTS → replace audio entirely
- Get this working end-to-end before adding complexity

### Phase 5 — Dubbing v2 (weeks 6–8)
- Add Demucs vocal separation + sentence/pause chunking + background-music mixing (Section 6, steps 3 & 4 & 8)
- This is the upgrade that takes it from "understandable dub" to "sounds produced"

### Phase 6 — TTS alternative (week 8+)
- `tts-service`: self-hosted Chatterbox, A/B test against MiniMax via `TTS_PROVIDER` env var

### Phase 7 — Optional, later
- Lip sync (Wav2Lip or HeyGen API) — only after v2 dubbing quality is validated and if clients ask for it

---

## 8. Security Checklist

| Rule | Applies to | How |
|---|---|---|
| **Secrets never in code or Git** | every service | `.env` in `.gitignore`; `.env.example` with placeholder values committed instead |
| **Internal services have no public URL** | `ai-gateway`, `tts-service`, `bot-bridge` | Railway private networking — confirm in Railway's current docs how to disable public domain for a service |
| **Internal services require a shared secret** | `ai-gateway`, `tts-service` | Every request must include `x-internal-key` matching `INTERNAL_API_KEY`; reject with 401 otherwise. Even on the private network, this stops a misconfigured service from hitting the wrong endpoint |
| **Verify every external webhook** | `comment-bot` | Check `X-Hub-Signature-256` (HMAC-SHA256 with `FB_APP_SECRET`) on every POST — reject if mismatched |
| **Telegram webhook verification** | handled by Chatwoot | Chatwoot manages its own Telegram secret-token check — no custom code needed |
| **Rate limiting on public endpoints** | `store/backend` AI chat route, `dubbing` job creation | e.g. 10 req/min/IP for chat, 5 req/hour/key for dubbing |
| **API key for dubbing clients** | `dubbing` | `x-api-key` header, checked against `api_keys` table (Section 5) |
| **CORS locked down** | `store/backend` | Only allow `Origin: https://mysite.com` |
| **Least privilege on API keys** | all services | Only `ai-gateway` holds `ANTHROPIC_API_KEY`/`GEMINI_API_KEY`. Only `dubbing` holds `MINIMAX_API_KEY`. No service holds a key it doesn't directly use |
| **HTTPS everywhere** | all public services | Automatic on Railway/Vercel — just confirm it's not disabled |
| **Cost monitoring** | `ai-gateway` | `ai_requests` / `ai_usage_logs` tables; add a daily scheduled check that messages you (via your own Telegram bot!) if spend crosses a threshold |

---

## 9. Conventions for Whoever Writes the Code

- **One folder, one service, one language.** Never let a Python file live inside a Node.js service's folder or vice versa.
- **Cross-service calls = HTTP only**, using `process.env.<SERVICE>_URL` — never a relative file import across service boundaries. This is what lets any service move to a different server later by changing one env var.
- **Every service ships:** `README.md` (what it does, how to run locally, required env vars), `.env.example`, `Dockerfile`.
- **New AI Gateway tool** → new file in `studio/ai-gateway/tools/`, exporting `{ name, description, input_schema, handler }`. Register it in the tool list for `store-admin`.
- **New bot platform** → do *not* create a new service. If Chatwoot supports the channel, add it in Chatwoot's UI — `bot-bridge` already handles any channel Chatwoot does.
- **New system prompt** → new `.md` file in `studio/ai-gateway/prompts/`, referenced by its context name. Never inline prompts in code.
- **Logging:** structured JSON (`{ level, service, message, ...context }`) so Railway's log search works across services.
- **Git discipline:** commit and push after every working session, even mid-feature. Tag known-good states (`git tag v0.1-store-working`). This is the single habit that prevents a repeat of the original lost-project problem.

---

## 10. Gap-Closing Checklist

Explicit recap of every issue raised while planning this, so nothing silently drops:

- [x] **Audio separation** — Demucs in dubbing v2 (Section 6, step 3)
- [x] **Sentence/pause-based chunking with timestamps** — dubbing v2 (Section 6, step 4)
- [x] **Public comment replies** — separate `comment-bot` service, shares `ai-gateway` (Section 3.6)
- [x] **No duplicated AI logic** — single `ai-gateway`, all prompts/tools centralized (Section 4)
- [x] **AI Gateway / TTS not abusable from the internet** — Railway private networking + internal key (Section 8)
- [x] **Cost runaway protection** — `ai_usage_logs` + daily alert (Section 8)
- [x] **"Lost the project again" risk** — monorepo + Phase 0 push-to-GitHub + git discipline (Sections 2, 7, 9)
- [ ] **Lip sync** — consciously deferred to Phase 7, not forgotten (Section 7)

---

## 11. Future-Proofing

If any one service outgrows this setup and needs to become its own product on its own domain:

1. It already has its own `Dockerfile` and `.env.example` — deploy it anywhere
2. Every URL it's called by is an env var (`<SERVICE>_URL`) — update one value in the caller's env
3. No other service imports its code directly — there's nothing to untangle

Example: `dubbing` takes off and you want `dubbing.newcompany.com` as a standalone product. Deploy it there, change `DUBBING_URL` wherever it's referenced (likely nowhere else actually calls it directly — clients call it directly via its API key). Zero code changes either way.