-- Server-only financial mutations. Browser roles receive no direct write access.

revoke insert, update, delete on table public.platform_finance_settings
  from anon, authenticated;
revoke insert, update, delete on table public.seller_settlements
  from anon, authenticated;
revoke insert, update, delete on table public.seller_ledger
  from anon, authenticated;
revoke insert, update, delete on table public.seller_payouts
  from anon, authenticated;
revoke insert, update, delete on table public.payout_events
  from anon, authenticated;
revoke insert, update, delete on table public.verified_payment_captures
  from anon, authenticated;
revoke insert, update, delete on table public.seller_refunds
  from anon, authenticated;
revoke insert, update, delete on table public.seller_payout_accounts
  from anon, authenticated;
revoke insert, update, delete on table public.seller_financial_holds
  from anon, authenticated;

-- Sellers can only select rows through RLS policies.
revoke insert, update, delete on table public.seller_settlements
  from public;
revoke insert, update, delete on table public.seller_ledger
  from public;
revoke insert, update, delete on table public.seller_payouts
  from public;
revoke insert, update, delete on table public.payout_events
  from public;
revoke insert, update, delete on table public.seller_payout_accounts
  from public;

-- Prevent direct identity or financial changes.
revoke execute on function public.calculate_marketplace_commission(bigint, integer)
  from public, anon, authenticated;
revoke execute on function public.record_verified_payment_capture(
  uuid, uuid, text, text, text, bigint
) from public, anon, authenticated;
revoke execute on function public.release_available_settlements(integer)
  from public, anon, authenticated;
revoke execute on function public.reserve_seller_payout(uuid, text)
  from public, anon, authenticated;
revoke execute on function public.record_payout_result(
  uuid, text, text, text, text, jsonb, text
) from public, anon, authenticated;
revoke execute on function public.record_completed_refund(uuid, text)
  from public, anon, authenticated;
