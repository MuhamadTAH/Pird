-- =============================================================================
-- Pird canonical schema
-- =============================================================================
-- One Supabase project, one Postgres instance. All four Pird services share
-- the same database and the same `auth.users` table (managed by Supabase Auth).
--
-- Migrations live in `/architecture/migrations/` as numbered files:
--   0001_init.sql, 0002_add_<thing>.sql, ...
-- This file is the human-readable canonical snapshot — not the live migration
-- runner. Medusa's tables are managed by Medusa's own migrator, not by us.
--
-- Service ownership of tables:
--   store      : products, orders, customers         (Medusa's managed schema)
--   bots       : conversations, bot_logs
--   dubbing    : dubbing_jobs, dubbing_chunks
--   ai-gateway : ai_requests
--   shared     : service_health (ops/heartbeat)
--   external   : auth.users                         (Supabase Auth owns it)
--
-- Conventions:
--   * UUID primary keys (pgcrypto gen_random_uuid())
--   * timestamptz for every timestamp column
--   * snake_case column names
--   * RLS enabled on every table we own; service_role bypasses policies,
--     per-customer policies use auth.uid() where applicable
-- =============================================================================

create extension if not exists "pgcrypto";

-- -----------------------------------------------------------------------------
-- Shared trigger: keep updated_at fresh
-- -----------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- =============================================================================
-- STORE (Medusa's managed schema)
-- =============================================================================
-- Medusa's migrator creates and maintains these tables. We document the
-- columns we expect to query from other services so cross-service HTTP
-- handlers know what fields exist. Do NOT hand-edit these in a migration;
-- add a Medusa migration or query through Medusa's API.
-- =============================================================================

-- products (id, title, handle, description, status, thumbnail, ...)
--   - id          uuid
--   - title       text
--   - handle      text  (slug)
--   - status      text
--   - thumbnail   text
--   - created_at  timestamptz
--   - updated_at  timestamptz
--   - deleted_at  timestamptz null

-- customers (Medusa's customer table; maps 1:1 to Supabase auth.users by email)
--   - id          uuid
--   - email       text   (matches auth.users.email)
--   - first_name  text
--   - last_name   text
--   - phone       text
--   - created_at  timestamptz
--   - updated_at  timestamptz

-- orders
--   - id            uuid
--   - customer_id   uuid null   (FK -> customers.id, nullable for guests)
--   - status        text        (pending, completed, canceled, ...)
--   - total         numeric     (in smallest currency unit)
--   - currency      text
--   - created_at    timestamptz
--   - updated_at    timestamptz

-- =============================================================================
-- BOTS
-- =============================================================================

create table if not exists public.conversations (
  id              uuid primary key default gen_random_uuid(),
  channel         text not null,                 -- 'telegram' | 'facebook' | 'instagram'
  external_user_id text not null,                -- the platform's user id
  customer_id     uuid null,                     -- FK -> auth.users.id once linked
  chatwoot_conv_id integer null,                 -- the Chatwoot conversation id
  last_message_at timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (channel, external_user_id)
);
create trigger conversations_set_updated_at
  before update on public.conversations
  for each row execute function public.set_updated_at();

create table if not exists public.bot_logs (
  id              uuid primary key default gen_random_uuid(),
  conversation_id uuid null references public.conversations(id) on delete set null,
  channel         text not null,
  direction       text not null,                 -- 'inbound' | 'outbound'
  payload         jsonb not null,                -- raw platform payload
  reply           jsonb null,                    -- what the bot replied (if any)
  status          text not null default 'ok',    -- 'ok' | 'error'
  error_message   text null,
  created_at      timestamptz not null default now()
);
create index if not exists bot_logs_conversation_id_idx
  on public.bot_logs (conversation_id);
create index if not exists bot_logs_created_at_idx
  on public.bot_logs (created_at desc);

-- =============================================================================
-- DUBBING
-- =============================================================================

create type public.dubbing_job_status as enum (
  'queued', 'processing', 'awaiting_review', 'completed', 'failed', 'canceled'
);

create table if not exists public.dubbing_jobs (
  id                uuid primary key default gen_random_uuid(),
  customer_id       uuid null,                   -- FK -> auth.users.id
  source_video_url  text not null,
  source_language   text not null default 'ckb', -- Kurdish Sorani
  target_language   text not null default 'acm', -- Iraqi Arabic
  status            public.dubbing_job_status not null default 'queued',
  output_video_url  text null,
  error_message     text null,
  total_chunks      integer not null default 0,
  completed_chunks  integer not null default 0,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create trigger dubbing_jobs_set_updated_at
  before update on public.dubbing_jobs
  for each row execute function public.set_updated_at();
create index if not exists dubbing_jobs_customer_id_idx
  on public.dubbing_jobs (customer_id);
create index if not exists dubbing_jobs_status_idx
  on public.dubbing_jobs (status);

create type public.dubbing_chunk_status as enum (
  'pending', 'translating', 'synthesizing', 'done', 'failed'
);

create table if not exists public.dubbing_chunks (
  id              uuid primary key default gen_random_uuid(),
  job_id          uuid not null references public.dubbing_jobs(id) on delete cascade,
  chunk_index     integer not null,
  start_seconds   numeric not null,
  end_seconds     numeric not null,
  source_text     text null,
  target_text     text null,
  audio_url       text null,
  status          public.dubbing_chunk_status not null default 'pending',
  error_message   text null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (job_id, chunk_index)
);
create trigger dubbing_chunks_set_updated_at
  before update on public.dubbing_chunks
  for each row execute function public.set_updated_at();
create index if not exists dubbing_chunks_job_id_idx
  on public.dubbing_chunks (job_id);

-- =============================================================================
-- AI GATEWAY
-- =============================================================================

create type public.ai_provider as enum ('anthropic', 'google', 'openai', 'minimax');
create type public.ai_status as enum ('ok', 'error', 'rate_limited');

create table if not exists public.ai_requests (
  id              uuid primary key default gen_random_uuid(),
  calling_service text not null,                 -- 'store' | 'bots' | 'dubbing' | 'studio'
  provider        public.ai_provider not null,
  model           text not null,                 -- e.g. 'claude-opus-4-8', 'gemini-2.5-pro'
  endpoint        text null,                     -- e.g. '/v1/messages'
  input_tokens    integer null,
  output_tokens   integer null,
  cost_usd        numeric null,
  latency_ms      integer null,
  status          public.ai_status not null default 'ok',
  error_message   text null,
  request_meta    jsonb null,                    -- calling user, conversation id, etc.
  created_at      timestamptz not null default now()
);
create index if not exists ai_requests_calling_service_idx
  on public.ai_requests (calling_service);
create index if not exists ai_requests_provider_idx
  on public.ai_requests (provider);
create index if not exists ai_requests_created_at_idx
  on public.ai_requests (created_at desc);

create table if not exists public.ai_usage_logs (
  id              bigint generated always as identity primary key,
  service         text not null,                 -- 'store' | 'bots' | 'dubbing' | 'studio'
  context         text not null,
  platform        text,
  input_tokens    integer,
  output_tokens   integer,
  estimated_cost_usd numeric(10,4),
  created_at      timestamptz default now()
);
create index if not exists ai_usage_logs_service_idx
  on public.ai_usage_logs (service);
create index if not exists ai_usage_logs_created_at_idx
  on public.ai_usage_logs (created_at desc);

-- =============================================================================
-- COMMENT BOT
-- =============================================================================

create table if not exists public.comment_log (
  id              bigint generated always as identity primary key,
  platform        text not null,                 -- 'facebook' | 'instagram'
  comment_id      text not null,
  post_id         text,
  action          text not null,                 -- 'replied' | 'hidden' | 'ignored'
  reply_text      text,
  created_at      timestamptz default now()
);
create index if not exists comment_log_comment_id_idx
  on public.comment_log (comment_id);

-- =============================================================================
-- DUBBING API KEYS (CLIENTS)
-- =============================================================================

create table if not exists public.api_keys (
  id              bigint generated always as identity primary key,
  key             text not null unique,
  owner_label     text,
  active          boolean default true,
  created_at      timestamptz default now()
);


-- =============================================================================
-- SHARED: service_health (ops heartbeat)
-- =============================================================================

create table if not exists public.service_health (
  service_name    text primary key,              -- 'store' | 'bots' | 'dubbing' | 'ai-gateway' | 'chatwoot'
  last_heartbeat  timestamptz not null default now(),
  status          text not null default 'ok',    -- 'ok' | 'degraded' | 'down'
  meta            jsonb null,                    -- version, git sha, etc.
  updated_at      timestamptz not null default now()
);
create trigger service_health_set_updated_at
  before update on public.service_health
  for each row execute function public.set_updated_at();

-- =============================================================================
-- EXTERNAL (comment only)
-- =============================================================================
-- auth.users is owned by Supabase Auth. Every Pird service and the storefront
-- authenticate against it. Cross-service foreign keys (e.g. conversations.customer_id,
-- dubbing_jobs.customer_id) point at auth.users.id. Do not create or alter
-- this table from a Pird migration.

-- =============================================================================
-- ROW LEVEL SECURITY
-- =============================================================================
-- RLS pattern for every Pird-owned table:
--   1. service_role bypasses all policies (used by backend services with the
--      service role key)
--   2. authenticated role gets a default-deny baseline via no policy
--   3. per-customer access is granted with auth.uid() = <owner column> where
--      it makes sense (dubbing_jobs.customer_id, etc.)
--
-- Backend services connect with the service_role key, so RLS does not block
-- server-to-server work. Policies exist so that if a future code path uses
-- the anon/authenticated key, customers can only see their own rows.
-- =============================================================================

-- BOTS
alter table public.conversations enable row level security;
alter table public.bot_logs     enable row level security;

create policy "service_role full access on conversations"
  on public.conversations
  for all
  to service_role
  using (true) with check (true);

create policy "service_role full access on bot_logs"
  on public.bot_logs
  for all
  to service_role
  using (true) with check (true);

create policy "customers read their own conversations"
  on public.conversations
  for select
  to authenticated
  using (customer_id = auth.uid());

create policy "customers read their own bot_logs"
  on public.bot_logs
  for select
  to authenticated
  using (
    conversation_id in (
      select id from public.conversations where customer_id = auth.uid()
    )
  );

-- DUBBING
alter table public.dubbing_jobs   enable row level security;
alter table public.dubbing_chunks enable row level security;

create policy "service_role full access on dubbing_jobs"
  on public.dubbing_jobs
  for all
  to service_role
  using (true) with check (true);

create policy "service_role full access on dubbing_chunks"
  on public.dubbing_chunks
  for all
  to service_role
  using (true) with check (true);

create policy "customers read their own dubbing_jobs"
  on public.dubbing_jobs
  for select
  to authenticated
  using (customer_id = auth.uid());

create policy "customers read their own dubbing_chunks"
  on public.dubbing_chunks
  for select
  to authenticated
  using (
    job_id in (
      select id from public.dubbing_jobs where customer_id = auth.uid()
    )
  );

-- AI GATEWAY
alter table public.ai_requests enable row level security;

create policy "service_role full access on ai_requests"
  on public.ai_requests
  for all
  to service_role
  using (true) with check (true);

alter table public.ai_usage_logs enable row level security;

create policy "service_role full access on ai_usage_logs"
  on public.ai_usage_logs
  for all
  to service_role
  using (true) with check (true);

-- COMMENT BOT
alter table public.comment_log enable row level security;

create policy "service_role full access on comment_log"
  on public.comment_log
  for all
  to service_role
  using (true) with check (true);

-- DUBBING API KEYS
alter table public.api_keys enable row level security;

create policy "service_role full access on api_keys"
  on public.api_keys
  for all
  to service_role
  using (true) with check (true);

-- ai_requests/ai_usage_logs are internal cost/usage data. Authenticated customers do NOT
-- read it directly; it is read by ops dashboards via the service role.

-- SHARED
alter table public.service_health enable row level security;

create policy "service_role full access on service_health"
  on public.service_health
  for all
  to service_role
  using (true) with check (true);

create policy "authenticated can read service_health"
  on public.service_health
  for select
  to authenticated
  using (true);
