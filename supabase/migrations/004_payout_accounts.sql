create table if not exists public.seller_payout_accounts (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.seller_profiles(id),
  provider text not null,
  provider_recipient_id text not null,
  currency text not null default 'KGS' check (currency = 'KGS'),
  status text not null default 'pending'
    check (status in ('pending', 'verified', 'disabled')),
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (seller_id, provider, currency)
);

create index if not exists seller_payout_accounts_seller_status_idx
  on public.seller_payout_accounts (seller_id, status);

alter table public.seller_payouts
  add constraint seller_payouts_account_fk
  foreign key (payout_account_id)
  references public.seller_payout_accounts(id);

alter table public.seller_settlements
  add constraint seller_settlements_payout_fk
  foreign key (payout_id)
  references public.seller_payouts(id);

alter table public.seller_payout_accounts enable row level security;

drop policy if exists seller_read_own_payout_accounts on public.seller_payout_accounts;
create policy seller_read_own_payout_accounts
on public.seller_payout_accounts
for select to authenticated
using (exists (
  select 1
  from public.seller_profiles sp
  where sp.id = seller_payout_accounts.seller_id
    and sp.user_id = (select auth.uid())
));
