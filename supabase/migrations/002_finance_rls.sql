-- RLS policies for seller-owned financial data.

alter table public.seller_settlements enable row level security;
alter table public.seller_ledger enable row level security;
alter table public.seller_payouts enable row level security;
alter table public.payout_events enable row level security;
alter table public.verified_payment_captures enable row level security;
alter table public.seller_refunds enable row level security;
alter table public.seller_financial_holds enable row level security;

drop policy if exists seller_read_own_settlements on public.seller_settlements;
create policy seller_read_own_settlements
on public.seller_settlements
for select to authenticated
using (exists (
  select 1
  from public.seller_profiles sp
  where sp.id = seller_settlements.seller_id
    and sp.user_id = (select auth.uid())
));

drop policy if exists seller_read_own_ledger on public.seller_ledger;
create policy seller_read_own_ledger
on public.seller_ledger
for select to authenticated
using (exists (
  select 1
  from public.seller_profiles sp
  where sp.id = seller_ledger.seller_id
    and sp.user_id = (select auth.uid())
));

drop policy if exists seller_read_own_payouts on public.seller_payouts;
create policy seller_read_own_payouts
on public.seller_payouts
for select to authenticated
using (exists (
  select 1
  from public.seller_profiles sp
  where sp.id = seller_payouts.seller_id
    and sp.user_id = (select auth.uid())
));

drop policy if exists seller_read_own_payout_events on public.payout_events;
create policy seller_read_own_payout_events
on public.payout_events
for select to authenticated
using (exists (
  select 1
  from public.seller_payouts payout
  join public.seller_profiles sp on sp.id = payout.seller_id
  where payout.id = payout_events.payout_id
    and sp.user_id = (select auth.uid())
));

drop policy if exists seller_read_own_refunds on public.seller_refunds;
create policy seller_read_own_refunds
on public.seller_refunds
for select to authenticated
using (exists (
  select 1
  from public.seller_profiles sp
  where sp.id = seller_refunds.seller_id
    and sp.user_id = (select auth.uid())
));
