# AI Gateway Service (INTERNAL ONLY)

The **only** door between Pird and external AI providers (Anthropic, Gemini, MiniMax, etc.). No other service may call a provider directly.

## Domain
- **Internal only.** No public URL. Reached over the private network.
- Local dev: `http://localhost:4000`

## Stack
- **Runtime:** Node.js
- **Framework:** Express
- **Database:** Supabase Postgres (for the `ai_requests` / `ai_usage_logs` logs)

## How to run locally
1. `cp .env.example .env` and fill in values
2. Install dependencies
3. Start dev server (`npm run dev`)

## Required env vars
See `.env.example` for the full list. Key ones:
- `AI_GATEWAY_URL` — internal URL of this service
- API keys: `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, `MINIMAX_API_KEY`
- `INTERNAL_API_KEY` — shared secret key for internal requests
- `SUPABASE_*` — for cost tracking tables

## Tables owned
`ai_requests` / `ai_usage_logs` (every provider call: provider, model, tokens, cost, latency, calling service, status — used for cost/usage accounting).

## Cross-service calls
The AI Gateway itself is a leaf service — it calls providers, not other Pird services. Other Pird services call INTO the AI Gateway via `AI_GATEWAY_URL`.
Never import code from other services.

