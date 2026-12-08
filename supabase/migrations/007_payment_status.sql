create table if not exists public.provider_payments (
  id uuid primary key default gen_random_uuid(),
  seller_order_id uuid not null unique
    references public.seller_orders(id),
  provider text not null,
  provider_payment_id text not null,
  amount_minor bigint not null check (amount_minor >= 0),
  currency text not null check (currency in ('KGS', 'USD')),
  status text not null
    check (status in ('pending', 'paid', 'failed', 'refunded')),
  provider_event_id text unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (provider, provider_payment_id)
);

create index if not exists provider_payments_status_idx
  on public.provider_payments (status);

alter table public.provider_payments enable row level security;

revoke insert, update, delete on table public.provider_payments
  from public, anon, authenticated;

create or replace function public.record_provider_payment(
  p_seller_order_id uuid,
  p_provider text,
  p_provider_payment_id text,
  p_amount_minor bigint,
  p_currency text,
  p_status text,
  p_provider_event_id text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
begin
  if p_status not in ('pending', 'paid', 'failed', 'refunded') then
    raise exception 'invalid payment status';
  end if;

  if p_currency not in ('KGS', 'USD') then
    raise exception 'invalid payment currency';
  end if;

  insert into public.provider_payments (
    seller_order_id,
    provider,
    provider_payment_id,
    amount_minor,
    currency,
    status,
    provider_event_id,
    updated_at
  )
  values (
    p_seller_order_id,
    p_provider,
    p_provider_payment_id,
    p_amount_minor,
    p_currency,
    p_status,
    p_provider_event_id,
    now()
  )
  on conflict (seller_order_id) do update
  set status = excluded.status,
      provider_event_id = coalesce(
        public.provider_payments.provider_event_id,
        excluded.provider_event_id
      ),
      updated_at = now()
  where public.provider_payments.status is distinct from excluded.status
  returning id into v_id;

  return v_id;
end;
$$;

revoke execute on function public.record_provider_payment(
  uuid, text, text, bigint, text, text, text
) from public, anon, authenticated;
