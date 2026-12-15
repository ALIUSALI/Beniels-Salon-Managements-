-- Read-only preflight for 20261214002000_financial_operations.sql.
-- Run after schema_integrity and access_onboarding, before financial_operations.
-- A zero count is expected for every violation check.
with checks as (
  select
    'commission_setting_invalid_effective_range'::text as check_name,
    count(*)::bigint as rows_found
  from public.commission_settings
  where effective_to is not null and effective_to < effective_from

  union all
  select 'overlapping_commission_settings', count(*)::bigint
  from public.commission_settings a
  join public.commission_settings b
    on a.salon_id = b.salon_id
   and a.employee_id is not distinct from b.employee_id
   and a.id < b.id
   and a.effective_from <= coalesce(b.effective_to, 'infinity'::date)
   and b.effective_from <= coalesce(a.effective_to, 'infinity'::date)

  union all
  select 'commission_setting_value_shape_invalid', count(*)::bigint
  from public.commission_settings
  where (type = 'percentage'
         and (percentage_basis_points is null or fixed_amount is not null))
     or (type = 'fixed'
         and (fixed_amount is null or percentage_basis_points is not null))

  union all
  select 'transaction_idempotency_key_empty_or_duplicate', count(*)::bigint
  from public.service_transactions t
  where length(btrim(t.idempotency_key)) = 0
     or exists (
       select 1
       from public.service_transactions other_t
       where other_t.salon_id = t.salon_id
         and other_t.idempotency_key = t.idempotency_key
         and other_t.id <> t.id
     )

  union all
  select 'payment_idempotency_key_empty_or_duplicate', count(*)::bigint
  from public.payments p
  where length(btrim(p.idempotency_key)) = 0
     or exists (
       select 1
       from public.payments other_p
       where other_p.salon_id = p.salon_id
         and other_p.idempotency_key = p.idempotency_key
         and other_p.id <> p.id
     )

  union all
  select 'payment_entry_reference_shape_invalid', count(*)::bigint
  from public.payments
  where not (
    (entry_type = 'receipt' and original_payment_id is null)
    or (entry_type = 'refund' and original_payment_id is not null)
  )

  union all
  select 'refund_original_payment_not_receipt_or_cross_tenant', count(*)::bigint
  from public.payments refund
  left join public.payments original
    on original.id = refund.original_payment_id
   and original.salon_id = refund.salon_id
   and original.transaction_id = refund.transaction_id
  where refund.entry_type = 'refund'
    and (original.id is null or original.entry_type <> 'receipt')

  union all
  select 'invalid_existing_transaction_balance', count(*)::bigint
  from public.service_transactions
  where amount_paid > amount_charged
     or outstanding_balance <> greatest(amount_charged - amount_paid, 0)

  union all
  select 'invalid_existing_transaction_payment_status', count(*)::bigint
  from public.service_transactions
  where not (
    (amount_paid = 0 and payment_status = 'unpaid')
    or (amount_paid > 0 and amount_paid < amount_charged and payment_status = 'partially_paid')
    or (amount_paid = amount_charged and payment_status = 'paid')
  )

  union all
  select 'invalid_existing_transaction_commission_split', count(*)::bigint
  from public.service_transactions
  where commission_amount < 0
     or salon_share < 0
     or commission_amount + salon_share <> amount_charged
)
select check_name, rows_found
from checks
order by check_name;
