# Comment Bot Service

This service handles Facebook and Instagram public post comments via Meta's Graph API.

## Port
- Local dev: `http://localhost:4002`
- Production: `https://studio.mysite.com/webhooks/comments`

## Stack
- Node.js (Express)

## Running Locally
1. `npm install`
2. `cp .env.example .env` and fill in secrets
3. `npm run dev`
