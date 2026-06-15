# Store Backend Service

Medusa.js backend for the Pird e-commerce store. The storefront lives separately in `store/storefront/`.

## Domain
- Production: `https://mysite.com/api` (reverse proxied)
- Local dev: `http://localhost:9000`

## Stack
- **Backend:** Medusa.js v2 (Node.js)
- **Database:** Its own dedicated Postgres DB (not Supabase)

## How to run locally
1. `cp .env.example .env` and fill in values
2. Install dependencies
3. Run Medusa migrations
4. Start Medusa dev server (`npm run dev`)


- `DATABASE_URL` — Medusa's Postgres database connection string
- `STORE_URL` — public URL of this service
- `AI_GATEWAY_URL` — internal AI gateway URL
- `INTERNAL_API_KEY` — shared secret for internal requests

## Tables owned
`products`, `orders`, `customers` — Medusa's managed schema (its own DB plugin).

## Cross-service calls
All other services are reached by HTTP using `process.env.<SERVICE>_URL`.
Never import code from other services.

