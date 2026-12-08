create or replace function public.reserve_seller_payout(
  p_seller_id uuid,
  p_provider text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_settings platform_finance_settings%rowtype;
  v_account seller_payout_accounts%rowtype;
  v_balance bigint;
  v_payout_id uuid;
  v_idempotency_key text;
begin
  select * into v_settings
  from public.platform_finance_settings
  where id = true;

  if not v_settings.payout_enabled then
    raise exception 'payouts are disabled';
  end if;

  perform pg_advisory_xact_lock(
    hashtext(p_seller_id::text)
  );

  select * into v_account
  from public.seller_payout_accounts
  where seller_id = p_seller_id
    and provider = p_provider
    and currency = 'KGS'
    and status = 'verified';

  if v_account.id is null then
    raise exception 'verified payout account not found';
  end if;

  select public.seller_available_balance(p_seller_id)
    into v_balance;

  if v_balance < v_settings.payout_minimum_kgs_minor then
    raise exception 'available balance is below payout minimum';
  end if;

  v_idempotency_key := 'payout:' || p_seller_id::text || ':' ||
    to_char(now(), 'YYYYMMDDHH24MISS') || ':' ||
    substr(gen_random_uuid()::text, 1, 8);

  insert into public.seller_payouts (
    seller_id,
    amount_kgs_minor,
    currency,
    status,
    provider,
    idempotency_key,
    payout_account_id
  )
  values (
    p_seller_id,
    v_balance,
    'KGS',
    'scheduled',
    p_provider,
    v_idempotency_key,
    v_account.id
  )
  returning id into v_payout_id;

  insert into public.seller_ledger (
    seller_id,
    payout_id,
    entry_type,
    amount_kgs_minor,
    reference_key,
    description
  )
  values (
    p_seller_id,
    v_payout_id,
    'payout_debit',
    -v_balance,
    'payout_debit:' || v_payout_id::text,
    'Payout reserved'
  );

  update public.seller_settlements
  set status = 'paid',
      payout_id = v_payout_id
  where seller_id = p_seller_id
    and status = 'available';

  return v_payout_id;
end;
$$;

revoke all on function public.reserve_seller_payout(uuid, text)
  from public, anon, authenticated;

create or replace function public.record_payout_result(
  p_payout_id uuid,
  p_status text,
  p_provider_transfer_id text,
  p_provider_event_id text,
  p_event_type text,
  p_event_data jsonb default '{}'::jsonb,
  p_failure_reason text default null
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_payout seller_payouts%rowtype;
  v_event_id uuid;
begin
  if p_status not in ('processing', 'paid', 'failed', 'cancelled') then
    raise exception 'invalid payout status';
  end if;

  if coalesce(p_provider_event_id, '') = '' then
    raise exception 'provider event id is required';
  end if;

  insert into public.payout_events (
    payout_id,
    event_type,
    provider_event_id,
    event_data
  )
  values (
    p_payout_id,
    p_event_type,
    p_provider_event_id,
    coalesce(p_event_data, '{}'::jsonb)
  )
  on conflict (provider_event_id) do nothing
  returning id into v_event_id;

  if v_event_id is null then
    return false;
  end if;

  select * into v_payout
  from public.seller_payouts
  where id = p_payout_id
  for update;

  if v_payout.id is null then
    raise exception 'payout not found';
  end if;

  if p_status = 'processing' then
    update public.seller_payouts
    set status = 'processing',
        provider_transfer_id = coalesce(p_provider_transfer_id, provider_transfer_id),
        processed_at = coalesce(processed_at, now())
    where id = p_payout_id;
    return true;
  end if;

  if p_status = 'paid' then
    update public.seller_payouts
    set status = 'paid',
        provider_transfer_id = coalesce(p_provider_transfer_id, provider_transfer_id),
        processed_at = coalesce(processed_at, now()),
        failure_reason = null
    where id = p_payout_id;
    return true;
  end if;

  if v_payout.status in ('failed', 'cancelled') then
    return true;
  end if;

  update public.seller_payouts
  set status = p_status,
      provider_transfer_id = coalesce(p_provider_transfer_id, provider_transfer_id),
      processed_at = coalesce(processed_at, now()),
      failure_reason = p_failure_reason
  where id = p_payout_id;

  insert into public.seller_ledger (
    seller_id,
    payout_id,
    entry_type,
    amount_kgs_minor,
    reference_key,
    description
  )
  values (
    v_payout.seller_id,
    v_payout.id,
    'payout_reversal',
    v_payout.amount_kgs_minor,
    'payout_reversal:' || v_payout.id::text,
    coalesce(p_failure_reason, 'Payout failed or cancelled')
  )
  on conflict (reference_key) do nothing;

  update public.seller_settlements
  set status = 'available',
      payout_id = null
  where payout_id = v_payout.id
    and status = 'paid';

  return true;
end;
$$;

revoke all on function public.record_payout_result(
  uuid, text, text, text, text, jsonb, text
) from public, anon, authenticated;
