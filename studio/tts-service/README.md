# TTS Service (INTERNAL ONLY)

This service wraps the self-hosted Chatterbox TTS model.

## Port
- Local dev: `http://localhost:8002`
- Production: Railway private network only (`http://tts-service.railway.internal:8002`)

## Stack
- Python (FastAPI)

## Running Locally
1. `pip install -r requirements.txt`
2. `cp .env.example .env` and fill in paths
3. `uvicorn main:app --port 8002`
