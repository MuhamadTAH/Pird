# AI Coding Instructions — Read This First

**How to use this file:** paste this at the start of every AI coding session for this project, alongside the user's request. If `structure.md` is also available, paste that too — `structure.md` is the MAP (what exists, where it lives, how services connect), this file is the RULEBOOK (how to build anything new without breaking that map or opening a security hole).

---

## Project in One Paragraph

This is a multi-service project for an Arabic-language e-commerce store with an AI assistant, AI-powered customer support across Telegram/Facebook/Instagram, and a video dubbing pipeline (Kurdish Sorani → Iraqi Arabic). It's built as a monorepo of small services in different languages (Node.js for the store/bots, Python for AI/media processing), connected only by HTTP calls and a shared database — never by direct code imports. One internal service, `ai-gateway`, is the single brain for every AI call in the whole project.

---

## Rule 1 — Check Before You Build

Before writing any new code, answer these three questions:

1. **Does something already do this?** AI calls → `ai-gateway`. DM replies → `bot-bridge`. Comment replies → `comment-bot`. Don't write a second version of an existing capability.
2. **Can this be a new file inside an existing service**, rather than a whole new service? A new AI Gateway tool, a new prompt file, a new route — these are usually additions to existing folders, not new top-level folders.
3. **What new secrets/env vars/database tables will this need?** List them explicitly before writing code. If the list is long, that's a signal this might be a new service — propose it before creating folders.

If a request doesn't obviously map to something in `structure.md`, say so and propose 1-2 placement options with a one-line tradeoff each. Don't silently invent a new top-level folder.

---

## Rule 2 — Language & Where It Lives

| The new code... | Use | Lives in |
|---|---|---|
| Adds/changes store logic (products, checkout, admin) | TypeScript (Medusa) | `store/backend/src/...` |
| Adds/changes a customer-facing page or component | TypeScript (Next.js) | `store/storefront/...` |
| Adds a new AI capability, tool, or system prompt | Node.js | `studio/ai-gateway/...` |
| Processes audio/video, or adds a new ML model | Python (FastAPI) | `studio/dubbing/...` or new `studio/<name>/` |
| Changes how DM replies behave | Node.js | `studio/bot-bridge/...` |
| Changes how public comment replies behave | Node.js | `studio/comment-bot/...` |
| Is genuinely new and not covered above | Python for ML/media, Node for everything else | propose a new `studio/<name>/` first |

**Default rule:** match the language of the service you're extending. Only introduce a new language when the task is a fundamentally different *kind* of work (e.g., model inference → Python) that the existing service's language can't reasonably do — not because you personally prefer it.

---

## Rule 3 — Security Pattern for New Code (apply this to EVERYTHING)

Run through this checklist for any new endpoint, service, or integration — no exceptions for "quick" additions.

**Secrets**
- New API key/credential → goes in that service's `.env`, added to `.env.example` as a placeholder. Never in code, never committed. Run `git status` before committing — if a `.env` file shows up, stop.
- A secret needed by only one service stays in that one service. Don't copy keys around "just in case."

**New public endpoint (anything reachable from the internet)**
- Add rate limiting in the *same change* that adds the endpoint, not as a follow-up.
- Validate every input's type/length/format before using it.
- If it accepts a file (video/image/audio): check MIME type and size *before* processing, reject early.
- Decide CORS explicitly — don't leave it open by default.

**New webhook receiver**
- Verify the signature/secret *before* treating the body as trusted data.
- Telegram → already handled by Chatwoot, don't build a parallel receiver.
- Meta (Facebook/Instagram) → `X-Hub-Signature-256` HMAC check, every time, no exceptions.

**New service**
- Decide internal-only vs. public *first*. If nothing outside the project calls it directly, it's internal (Railway private network) — full stop.
- Internal services check the `x-internal-key` header on every route.
- New service = new `.env.example` + new `README.md` + new `Dockerfile`. Non-negotiable, even for something small.

**New database table**
- Enable Row Level Security immediately, default policy = deny to `anon`/`authenticated`.
- Only a backend service's `service_key` should touch it.

**Shell commands / ffmpeg / external processes**
- Never interpolate user-controlled strings directly into a shell command string.
- Use library bindings or argument arrays (e.g., `fluent-ffmpeg`, Python `subprocess` with a list) — not string-concatenated commands.

**Dependencies**
- Before installing something new: is it actively maintained? Do you already have something that does this?
- Pin versions in the lockfile, don't leave them floating.

---

## Rule 4 — Connecting to the Rest of the System

- **Need AI** (chat, translation, transcription, generation)? → call `ai-gateway`'s `/ai/...` endpoints. Never call Anthropic/Gemini/MiniMax directly from a new service. If you think you need to, that capability probably belongs in `ai-gateway` as a new endpoint or tool instead.
- **Need store data** (products, orders, inventory)? → Medusa Admin API. If an AI agent needs it, add it as a tool in `ai-gateway` (see `Structure.md` Section 4) — don't hand a new service its own Medusa token.
- **Need to message a user on Telegram/FB/IG (DM)?** → through Chatwoot's API, following the `bot-bridge` pattern. Don't build a new platform-specific bot.
- **Need to reply to a public comment/post?** → follow `comment-bot`'s pattern (Graph API). Don't build a new service for this.
- **Need to store new data?** → Supabase, per the "three databases" rule. Never add new tables to Medusa's or Chatwoot's database.

---

## Rule 5 — Code Structure & Style

- One service = one folder = one language = one `Dockerfile` = one `README.md`. No exceptions.
- Config via env vars, validated at startup — if a required var is missing, fail immediately with a clear error message. Don't limp along with `undefined`.
- Logging: structured (`{ level, service, message, ...context }`), not bare `console.log` / `print`.
- Errors: never swallow silently. Log it, return a real status code, and for background jobs (like dubbing), write the error into the job's `error` field.
- Naming: `snake_case` for Python, `camelCase` for JS/TS variables and functions, `kebab-case` for folders and filenames.

---

## Rule 6 — Cost & Resource Awareness

- Every call to `ai-gateway` costs real money (Claude/Gemini API usage). No unbounded loops, no retry-without-limit — cap retries at 3 with backoff.
- Large media (video/audio): stream or process in chunks. Never load a full video into memory.
- Background jobs always have `status` + `error` fields and a timeout — a job stuck "processing" for too long should auto-fail, not hang forever.
- Before integrating a new external API, check its rate limits and respect them in code — don't discover them in production.

---

## Rule 7 — Before Calling It Done

- [ ] Runs using only `.env.example` values (filled in) — no undocumented env vars
- [ ] Handles the happy path *and* at least one failure case (bad input, upstream API timeout/error)
- [ ] New env vars added to that service's `.env.example`
- [ ] New public endpoint has rate limiting + input validation
- [ ] New webhook has signature verification
- [ ] If this adds a new service or connection, say so explicitly — `structure.md` needs updating to match

---

## Rule 8 — Git Habits

- Commit after every working increment, even partial ones.
- Run `git status` before every commit. If a `.env` file appears in the list, stop and check `.gitignore` first.
- Commit messages describe what and where: `feat(dubbing): add Demucs separation step` — not `update stuff`.
- Tag known-good states when a phase finishes: `git tag v0.2-dm-bots-working`.

---

## Rule 9 — Kurdish Sorani / Iraqi Arabic Specifics

- Kurdish Sorani is low-resource. Never assume an "Arabic" or "Kurdish" NLP/TTS/ASR tool handles it well without testing on real audio/text first.
- "Arabic," "Iraqi Arabic dialect," and "Kurdish Sorani" are three different things. Any prompt touching translation must name the exact language/dialect explicitly — never just "Arabic."
- Test any new UI with real Sorani/Arabic text, not Latin placeholders — RTL layout bugs and text-overflow issues often only show up with real script and word lengths.

---

## Rule 10 — When Uncertain

- A request doesn't fit an existing service? Propose 1-2 placement options with a one-line tradeoff each, and wait for a decision before creating new folders.
- Want to add a new third-party library or API? Name it, say what it's for, and what it replaces or adds — before installing it.
- About to edit a file in a service you weren't asked to touch? Stop and flag it instead of "fixing it while you're in there."