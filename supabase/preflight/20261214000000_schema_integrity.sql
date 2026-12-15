-- Read-only preflight for 20261214000000_schema_integrity.sql.
-- Run after the initial migration and before applying schema_integrity.
-- A zero count is expected for every violation check. The opening-receipt
-- count is informational: those rows are reconciled by the migration.
-- transaction_items.salon_id is newly added and copied from its parent during
-- migration; validate the existing parent and service tenant relationship here.
-- profiles.employee_id and payments.original_payment_id are new nullable
-- columns with no backfill, and commission_reversals is newly created empty.
with checks as (
  select
    'payment_ledger_exceeds_transaction_amount_paid'::text as check_name,
    count(*)::bigint as rows_found
  from public.service_transactions t
  where coalesce((
    select sum(p.amount)
    from public.payments p
    where p.transaction_id = t.id
  ), 0) > t.amount_paid

  union all
  select 'transactions_overpaid', count(*)::bigint
  from public.service_transactions
  where amount_paid > amount_charged

  union all
  select 'transactions_with_opening_receipt_reconciliation', count(*)::bigint
  from public.service_transactions t
  where t.amount_paid > coalesce((
    select sum(p.amount)
    from public.payments p
    where p.transaction_id = t.id
  ), 0)

  union all
  select 'negative_commission_amount', count(*)::bigint
  from public.service_transactions
  where commission_amount < 0

  union all
  select 'negative_salon_share', count(*)::bigint
  from public.service_transactions
  where salon_share < 0

  union all
  select 'invalid_commission_rate_basis_points', count(*)::bigint
  from public.service_transactions
  where commission_rate_basis_points is not null
    and commission_rate_basis_points not between 0 and 10000

  union all
  select 'transaction_financial_split_mismatch', count(*)::bigint
  from public.service_transactions
  where commission_amount + salon_share <> amount_charged

  union all
  select 'transaction_item_negative_amounts', count(*)::bigint
  from public.transaction_items
  where original_price < 0 or discount < 0 or amount_charged < 0

  union all
  select 'transaction_item_discount_exceeds_price', count(*)::bigint
  from public.transaction_items
  where discount > original_price

  union all
  select 'transaction_item_charge_mismatch', count(*)::bigint
  from public.transaction_items
  where amount_charged <> original_price - discount

  union all
  select 'empty_payment_reference_or_method', count(*)::bigint
  from public.payments
  where btrim(payment_reference) = '' or btrim(payment_method) = ''

  union all
  select 'commission_employee_cross_salon', count(*)::bigint
  from public.commission_settings cs
  join public.employees e on e.id = cs.employee_id
  where cs.employee_id is not null and cs.salon_id <> e.salon_id

  union all
  select 'commission_setting_missing_salon', count(*)::bigint
  from public.commission_settings cs
  left join public.salons s on s.id = cs.salon_id
  where s.id is null

  union all
  select 'attendance_missing_salon', count(*)::bigint
  from public.attendance a
  left join public.salons s on s.id = a.salon_id
  where s.id is null

  union all
  select 'transaction_employee_cross_salon', count(*)::bigint
  from public.service_transactions t
  join public.employees e on e.id = t.employee_id
  where t.salon_id <> e.salon_id

  union all
  select 'transaction_customer_cross_salon', count(*)::bigint
  from public.service_transactions t
  join public.customers c on c.id = t.customer_id
  where t.customer_id is not null and t.salon_id <> c.salon_id

  union all
  select 'transaction_item_missing_parent', count(*)::bigint
  from public.transaction_items i
  left join public.service_transactions t on t.id = i.transaction_id
  where t.id is null

  union all
  select 'transaction_item_service_cross_salon', count(*)::bigint
  from public.transaction_items i
  join public.service_transactions t on t.id = i.transaction_id
  join public.services s on s.id = i.service_id
  where i.service_id is not null and t.salon_id <> s.salon_id

  union all
  select 'transaction_item_missing_service', count(*)::bigint
  from public.transaction_items i
  left join public.services s on s.id = i.service_id
  where i.service_id is not null and s.id is null

  union all
  select 'payment_transaction_cross_salon', count(*)::bigint
  from public.payments p
  join public.service_transactions t on t.id = p.transaction_id
  where p.salon_id <> t.salon_id

  union all
  select 'employee_missing_salon', count(*)::bigint
  from public.employees e
  left join public.salons s on s.id = e.salon_id
  where s.id is null

  union all
  select 'service_missing_salon', count(*)::bigint
  from public.services s
  left join public.salons salon on salon.id = s.salon_id
  where salon.id is null

  union all
  select 'customer_missing_salon', count(*)::bigint
  from public.customers c
  left join public.salons s on s.id = c.salon_id
  where s.id is null

  union all
  select 'transaction_missing_salon', count(*)::bigint
  from public.service_transactions t
  left join public.salons s on s.id = t.salon_id
  where s.id is null

  union all
  select 'attendance_employee_missing_or_cross_salon', count(*)::bigint
  from public.attendance a
  left join public.employees e on e.id = a.employee_id
  where e.id is null or a.salon_id <> e.salon_id

  union all
  select 'profile_employee_missing_or_cross_salon', count(*)::bigint
  from public.profiles p
  left join public.employees e on e.id = p.employee_id
  where p.employee_id is not null
    and (
      e.id is null
      or p.salon_id is null
      or p.salon_id <> e.salon_id
    )

  union all
  select 'payment_missing_salon', count(*)::bigint
  from public.payments p
  left join public.salons s on s.id = p.salon_id
  where s.id is null

  union all
  select 'audit_log_missing_salon', count(*)::bigint
  from public.audit_logs a
  left join public.salons s on s.id = a.salon_id
  where s.id is null
)
select check_name, rows_found
from checks
order by check_name;
