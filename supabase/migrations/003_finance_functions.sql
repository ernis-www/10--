create or replace function public.calculate_marketplace_commission(
  gross_minor bigint,
  commission_bps integer
)
returns table(commission_minor bigint, seller_net_minor bigint)
language sql
immutable
strict
as $$
  select
    floor((gross_minor::numeric * commission_bps + 5000) / 10000)::bigint,
    gross_minor -
      floor((gross_minor::numeric * commission_bps + 5000) / 10000)::bigint;
$$;

create or replace function public.record_verified_payment_capture(
  p_seller_order_id uuid,
  p_seller_id uuid,
  p_provider text,
  p_provider_payment_id text,
  p_provider_event_id text,
  p_amount_kgs_minor bigint
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_capture_id uuid;
  v_existing_id uuid;
  v_existing_amount bigint;
  v_existing_seller_id uuid;
  v_order_seller_id uuid;
  v_order_total_kgs_minor bigint;
  v_settings platform_finance_settings%rowtype;
  v_commission bigint;
  v_net bigint;
  v_available_at timestamptz;
begin
  if p_amount_kgs_minor < 0 or coalesce(p_provider_event_id, '') = '' then
    raise exception 'invalid capture input';
  end if;

  select seller_id, total_kgs_minor
    into v_order_seller_id, v_order_total_kgs_minor
  from public.seller_orders
  where id = p_seller_order_id;

  if v_order_seller_id is null then
    raise exception 'seller order not found';
  end if;

  if v_order_seller_id <> p_seller_id
    or v_order_total_kgs_minor <> p_amount_kgs_minor then
    raise exception 'capture does not match seller order';
  end if;

  select * into v_settings
  from public.platform_finance_settings
  where id = true;

  select id, amount_kgs_minor, seller_id
    into v_existing_id, v_existing_amount, v_existing_seller_id
  from public.verified_payment_captures
  where seller_order_id = p_seller_order_id;

  if v_existing_id is not null then
    if v_existing_amount <> p_amount_kgs_minor
      or v_existing_seller_id <> p_seller_id then
      raise exception 'capture conflicts with existing capture';
    end if;
    return v_existing_id;
  end if;

  insert into public.verified_payment_captures (
    seller_order_id,
    seller_id,
    provider,
    provider_payment_id,
    provider_event_id,
    amount_kgs_minor,
    currency
  )
  values (
    p_seller_order_id,
    p_seller_id,
    p_provider,
    p_provider_payment_id,
    p_provider_event_id,
    p_amount_kgs_minor,
    'KGS'
  )
  on conflict (seller_order_id) do nothing
  returning id into v_capture_id;

  if v_capture_id is null then
    select id into v_capture_id
    from public.verified_payment_captures
    where seller_order_id = p_seller_order_id;
  end if;

  select commission_minor, seller_net_minor
    into v_commission, v_net
  from public.calculate_marketplace_commission(
    p_amount_kgs_minor,
    v_settings.commission_bps
  );

  v_available_at := now()
    + make_interval(days => v_settings.payout_delay_days);

  insert into public.seller_settlements (
    seller_order_id,
    seller_id,
    gross_kgs_minor,
    commission_bps,
    commission_kgs_minor,
    seller_net_kgs_minor,
    status,
    available_at
  )
  values (
    p_seller_order_id,
    p_seller_id,
    p_amount_kgs_minor,
    v_settings.commission_bps,
    v_commission,
    v_net,
    'held',
    v_available_at
  )
  on conflict (seller_order_id) do nothing;

  return v_capture_id;
end;
$$;

revoke all on function public.record_verified_payment_capture(
  uuid, uuid, text, text, text, bigint
) from public, anon, authenticated;

create or replace function public.release_available_settlements(p_limit integer default 100)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_settlement record;
  v_count integer := 0;
  v_active_refunds integer;
  v_active_holds integer;
begin
  for v_settlement in
    select s.*
    from public.seller_settlements s
    join public.seller_orders o on o.id = s.seller_order_id
    where s.status = 'held'
      and s.available_at <= now()
      and o.delivered_at is not null
    order by s.available_at
    for update of s
    limit greatest(p_limit, 0)
  loop
    select count(*)
      into v_active_refunds
    from public.seller_refunds r
    where r.seller_order_id = v_settlement.seller_order_id
      and r.status in ('requested', 'approved', 'processing');

    select count(*)
      into v_active_holds
    from public.seller_financial_holds h
    where h.seller_id = v_settlement.seller_id
      and h.status = 'active'
      and (h.seller_order_id is null
        or h.seller_order_id = v_settlement.seller_order_id);

    if v_active_refunds = 0 and v_active_holds = 0 then
      update public.seller_settlements
      set status = 'available'
      where id = v_settlement.id
        and status = 'held';

      insert into public.seller_ledger (
        seller_id,
        seller_order_id,
        entry_type,
        amount_kgs_minor,
        reference_key,
        description
      )
      values (
        v_settlement.seller_id,
        v_settlement.seller_order_id,
        'sale_credit',
        v_settlement.seller_net_kgs_minor,
        'sale_credit:' || v_settlement.seller_order_id::text,
        'Sale settlement released'
      )
      on conflict (reference_key) do nothing;

      v_count := v_count + 1;
    end if;
  end loop;

  return v_count;
end;
$$;

revoke all on function public.release_available_settlements(integer)
  from public, anon, authenticated;

create or replace function public.seller_available_balance(p_seller_id uuid)
returns bigint
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(sum(amount_kgs_minor), 0)::bigint
  from public.seller_ledger
  where seller_id = p_seller_id;
$$;

revoke all on function public.seller_available_balance(uuid)
  from public, anon, authenticated;

create or replace function public.record_completed_refund(
  p_refund_id uuid,
  p_provider_refund_id text default null
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_refund seller_refunds%rowtype;
begin
  select *
    into v_refund
  from public.seller_refunds
  where id = p_refund_id
  for update;

  if v_refund.id is null then
    raise exception 'refund not found';
  end if;

  if v_refund.status = 'completed' then
    return false;
  end if;

  if v_refund.status not in ('approved', 'processing') then
    raise exception 'refund status does not allow completion';
  end if;

  insert into public.seller_ledger (
    seller_id,
    seller_order_id,
    entry_type,
    amount_kgs_minor,
    reference_key,
    description
  )
  values (
    v_refund.seller_id,
    v_refund.seller_order_id,
    'refund_debit',
    -v_refund.amount_kgs_minor,
    'refund_debit:' || v_refund.id::text,
    'Refund completed'
  )
  on conflict (reference_key) do nothing;

  update public.seller_refunds
  set status = 'completed',
      provider_refund_id = coalesce(p_provider_refund_id, provider_refund_id),
      completed_at = coalesce(completed_at, now())
  where id = p_refund_id;

  return true;
end;
$$;

revoke all on function public.record_completed_refund(uuid, text)
  from public, anon, authenticated;

create or replace function public.protect_financial_ledger()
returns trigger
language plpgsql
as $$
begin
  raise exception 'seller_ledger is append-only';
end;
$$;

drop trigger if exists seller_ledger_append_only_update
  on public.seller_ledger;
create trigger seller_ledger_append_only_update
before update on public.seller_ledger
for each row execute function public.protect_financial_ledger();

drop trigger if exists seller_ledger_append_only_delete
  on public.seller_ledger;
create trigger seller_ledger_append_only_delete
before delete on public.seller_ledger
for each row execute function public.protect_financial_ledger();
