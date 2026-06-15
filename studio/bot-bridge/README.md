# Bot Bridge Service (INTERNAL ONLY)

This service bridges Chatwoot to the AI Gateway for Telegram, Facebook, and Instagram DMs.

## Port
- Local dev: `http://localhost:4001`
- Production: Railway private network only (`http://bot-bridge.railway.internal:4001`)

## Stack
- Node.js (Express)

## Running Locally
1. `npm install`
2. `cp .env.example .env` and fill in secrets
3. `npm run dev`
