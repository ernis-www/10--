-- Marketplace finance schema.
-- Assumes public.seller_profiles(id, user_id) and public.seller_orders(id, seller_id)
-- already exist. Do not run against production before adapting foreign keys and types.

create extension if not exists pgcrypto;

create table if not exists public.platform_finance_settings (
  id boolean primary key default true check (id = true),
  commission_bps integer not null default 1000
    check (commission_bps between 0 and 10000),
  payout_currency text not null default 'KGS'
    check (payout_currency = 'KGS'),
  payout_delay_days integer not null default 7
    check (payout_delay_days between 0 and 90),
  payout_minimum_kgs_minor bigint not null default 10000
    check (payout_minimum_kgs_minor >= 0),
  payout_enabled boolean not null default false,
  updated_at timestamptz not null default now()
);

insert into public.platform_finance_settings (id)
values (true)
on conflict (id) do nothing;

create table if not exists public.seller_settlements (
  id uuid primary key default gen_random_uuid(),
  seller_order_id uuid not null unique
    references public.seller_orders(id),
  seller_id uuid not null
    references public.seller_profiles(id),
  payout_id uuid,
  gross_kgs_minor bigint not null check (gross_kgs_minor >= 0),
  commission_bps integer not null
    check (commission_bps between 0 and 10000),
  commission_kgs_minor bigint not null
    check (commission_kgs_minor >= 0),
  seller_net_kgs_minor bigint not null
    check (seller_net_kgs_minor >= 0),
  status text not null default 'pending'
    check (status in ('pending', 'held', 'available', 'paid', 'reversed')),
  available_at timestamptz,
  captured_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  check (gross_kgs_minor =
    commission_kgs_minor + seller_net_kgs_minor)
);

create table if not exists public.seller_payouts (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.seller_profiles(id),
  amount_kgs_minor bigint not null check (amount_kgs_minor > 0),
  currency text not null default 'KGS' check (currency = 'KGS'),
  status text not null default 'scheduled'
    check (status in ('scheduled', 'processing', 'paid', 'failed', 'cancelled')),
  provider text not null,
  provider_transfer_id text unique,
  idempotency_key text not null unique,
  payout_account_id uuid,
  scheduled_at timestamptz not null default now(),
  processed_at timestamptz,
  failure_reason text,
  created_at timestamptz not null default now()
);

create table if not exists public.seller_ledger (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.seller_profiles(id),
  seller_order_id uuid references public.seller_orders(id),
  payout_id uuid references public.seller_payouts(id),
  entry_type text not null check (entry_type in (
    'sale_credit',
    'refund_debit',
    'payout_debit',
    'payout_reversal',
    'adjustment'
  )),
  amount_kgs_minor bigint not null check (amount_kgs_minor <> 0),
  reference_key text not null unique,
  description text,
  created_at timestamptz not null default now()
);

create table if not exists public.payout_events (
  id uuid primary key default gen_random_uuid(),
  payout_id uuid not null references public.seller_payouts(id),
  event_type text not null,
  provider_event_id text unique,
  event_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.verified_payment_captures (
  id uuid primary key default gen_random_uuid(),
  seller_order_id uuid not null unique
    references public.seller_orders(id),
  seller_id uuid not null
    references public.seller_profiles(id),
  provider text not null,
  provider_payment_id text not null,
  provider_event_id text not null unique,
  amount_kgs_minor bigint not null check (amount_kgs_minor >= 0),
  currency text not null default 'KGS',
  captured_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (provider, provider_payment_id)
);

create table if not exists public.seller_refunds (
  id uuid primary key default gen_random_uuid(),
  seller_order_id uuid not null references public.seller_orders(id),
  seller_id uuid not null references public.seller_profiles(id),
  amount_kgs_minor bigint not null check (amount_kgs_minor > 0),
  status text not null
    check (status in ('requested', 'approved', 'processing', 'completed', 'rejected')),
  provider_refund_id text,
  idempotency_key text not null unique,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create table if not exists public.seller_financial_holds (
  id uuid primary key default gen_random_uuid(),
  seller_order_id uuid references public.seller_orders(id),
  seller_id uuid not null references public.seller_profiles(id),
  reason text not null,
  status text not null default 'active'
    check (status in ('active', 'released')),
  created_at timestamptz not null default now(),
  released_at timestamptz
);

create index if not exists seller_settlements_seller_status_idx
  on public.seller_settlements (seller_id, status);
create index if not exists seller_settlements_available_idx
  on public.seller_settlements (available_at)
  where status = 'held';
create index if not exists seller_ledger_seller_created_idx
  on public.seller_ledger (seller_id, created_at);
create index if not exists seller_ledger_seller_id_idx
  on public.seller_ledger (seller_id);
create index if not exists seller_payouts_seller_status_idx
  on public.seller_payouts (seller_id, status);
create index if not exists seller_refunds_order_status_idx
  on public.seller_refunds (seller_order_id, status);
create index if not exists seller_financial_holds_order_status_idx
  on public.seller_financial_holds (seller_order_id, status);
