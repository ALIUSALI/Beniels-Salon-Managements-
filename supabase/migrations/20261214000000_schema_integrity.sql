-- Forward-only hardening: retain the original migration and migrate existing
-- rows into the immutable payment ledger before enforcing its invariants.

alter table public.profiles
  add column employee_id uuid;

alter table public.profiles
  drop constraint profiles_role_check;

alter table public.profiles
  add constraint profiles_role_check
  check (role in ('owner', 'admin', 'manager', 'employee'));

alter table public.service_transactions
  add column idempotency_key text;

update public.service_transactions
set idempotency_key = 'legacy-transaction:' || id::text
where idempotency_key is null;

alter table public.service_transactions
  alter column idempotency_key set not null;

alter table public.payments
  add column entry_type text not null default 'receipt'
    check (entry_type in ('receipt', 'refund')),
  add column idempotency_key text not null default gen_random_uuid()::text,
  add column original_payment_id uuid;

alter table public.transaction_items
  add column salon_id uuid;

update public.transaction_items item
set salon_id = transaction_row.salon_id
from public.service_transactions transaction_row
where transaction_row.id = item.transaction_id
  and item.salon_id is null;

alter table public.transaction_items
  alter column salon_id set not null;

do $$
begin
  if exists (
    select 1
    from public.service_transactions t
    left join lateral (
      select coalesce(sum(p.amount), 0) as recorded
      from public.payments p
      where p.transaction_id = t.id
        and p.entry_type = 'receipt'
    ) ledger on true
    where ledger.recorded > t.amount_paid
  ) then
    raise exception 'Payment ledger exceeds transaction.amount_paid; reconcile this data before applying schema_integrity';
  end if;

  if exists (
    select 1
    from public.service_transactions
    where amount_paid > amount_charged
  ) then
    raise exception 'A transaction is overpaid; reconcile it before applying schema_integrity';
  end if;
end;
$$;

-- Preserve amounts collected by the old transaction form, which did not create
-- a payment row for its initial amount_paid value.
insert into public.payments (
  salon_id,
  transaction_id,
  payment_reference,
  amount,
  payment_method,
  payment_date,
  notes,
  created_by,
  idempotency_key
)
select
  t.salon_id,
  t.id,
  'MIGRATION-OPENING-' || t.id::text,
  t.amount_paid - coalesce(ledger.recorded, 0),
  'Legacy reconciliation',
  t.transaction_date,
  'Opening receipt reconciled from the pre-ledger transaction amount.',
  t.created_by,
  'migration-opening:' || t.id::text
from public.service_transactions t
cross join lateral (
  select coalesce(sum(p.amount), 0) as recorded
  from public.payments p
  where p.transaction_id = t.id
    and p.entry_type = 'receipt'
) ledger
where t.amount_paid > ledger.recorded;

with ledger_totals as (
  select
    t.id,
    coalesce(sum(
      case when p.entry_type = 'receipt' then p.amount else -p.amount end
    ), 0) as net_paid
  from public.service_transactions t
  left join public.payments p on p.transaction_id = t.id
  group by t.id
)
update public.service_transactions t
set
  amount_paid = ledger_totals.net_paid,
  outstanding_balance = greatest(t.amount_charged - ledger_totals.net_paid, 0),
  payment_status = case
    when ledger_totals.net_paid <= 0 then 'unpaid'
    when ledger_totals.net_paid < t.amount_charged then 'partially_paid'
    else 'paid'
  end
from ledger_totals
where ledger_totals.id = t.id;

alter table public.service_transactions
  add constraint service_transactions_amount_paid_le_charge
    check (amount_paid <= amount_charged),
  add constraint service_transactions_balance_matches_paid
    check (outstanding_balance = greatest(amount_charged - amount_paid, 0)),
  add constraint service_transactions_status_matches_paid
    check (
      (amount_paid = 0 and payment_status = 'unpaid')
      or (amount_paid > 0 and amount_paid < amount_charged and payment_status = 'partially_paid')
      or (amount_paid = amount_charged and payment_status = 'paid')
    ),
  add constraint service_transactions_commission_nonnegative
    check (commission_amount >= 0),
  add constraint service_transactions_share_nonnegative
    check (salon_share >= 0),
  add constraint service_transactions_commission_rate_valid
    check (commission_rate_basis_points is null or commission_rate_basis_points between 0 and 10000),
  add constraint service_transactions_financial_split_matches
    check (commission_amount + salon_share = amount_charged);

alter table public.transaction_items
  add constraint transaction_items_amounts_nonnegative
    check (original_price >= 0 and discount >= 0 and amount_charged >= 0),
  add constraint transaction_items_discount_not_over_price
    check (discount <= original_price),
  add constraint transaction_items_charge_matches_discount
    check (amount_charged = original_price - discount);

alter table public.payments
  add constraint payments_entry_reference_shape
    check (
      (entry_type = 'receipt' and original_payment_id is null)
      or (entry_type = 'refund' and original_payment_id is not null)
    ),
  add constraint payments_idempotency_key_nonempty
    check (length(btrim(idempotency_key)) > 0),
  add constraint payments_reference_nonempty
    check (length(btrim(payment_reference)) > 0),
  add constraint payments_method_nonempty
    check (length(btrim(payment_method)) > 0),
  add constraint payments_id_salon_unique unique (id, salon_id),
  add constraint payments_id_salon_transaction_unique unique (id, salon_id, transaction_id),
  add constraint payments_idempotency_unique unique (salon_id, idempotency_key);

alter table public.service_transactions
  add constraint service_transactions_id_salon_unique unique (id, salon_id);

create table public.commission_reversals (
  id uuid primary key default gen_random_uuid(),
  salon_id uuid not null references public.salons(id) on delete restrict,
  transaction_id uuid not null,
  refund_payment_id uuid not null,
  amount numeric(12,2) not null check (amount >= 0),
  created_by uuid references auth.users(id),
  reason text not null,
  created_at timestamptz not null default now(),
  constraint commission_reversals_refund_unique unique (refund_payment_id),
  constraint commission_reversals_transaction_salon_fk
    foreign key (transaction_id, salon_id)
    references public.service_transactions(id, salon_id)
    on delete restrict,
  constraint commission_reversals_payment_salon_fk
    foreign key (refund_payment_id, salon_id, transaction_id)
    references public.payments(id, salon_id, transaction_id)
    on delete restrict
);

alter table public.commission_reversals enable row level security;

-- Composite unique keys let PostgreSQL enforce tenant consistency across
-- foreign-key relationships, not just at the application layer.
alter table public.employees
  add constraint employees_id_salon_unique unique (id, salon_id);

alter table public.services
  add constraint services_id_salon_unique unique (id, salon_id);

alter table public.customers
  add constraint customers_id_salon_unique unique (id, salon_id);

alter table public.service_transactions
  add constraint service_transactions_idempotency_unique unique (salon_id, idempotency_key);

create unique index profiles_employee_id_unique
  on public.profiles(employee_id)
  where employee_id is not null;

-- Remove cascading foreign keys that could erase operational or financial
-- history. Records are archived/reversed rather than physically deleted.
alter table public.employees drop constraint employees_salon_id_fkey;
alter table public.commission_settings
  drop constraint commission_settings_salon_id_fkey,
  drop constraint commission_settings_employee_id_fkey;
alter table public.attendance
  drop constraint attendance_salon_id_fkey,
  drop constraint attendance_employee_id_fkey;
alter table public.services drop constraint services_salon_id_fkey;
alter table public.customers drop constraint customers_salon_id_fkey;
alter table public.service_transactions
  drop constraint service_transactions_salon_id_fkey,
  drop constraint service_transactions_customer_id_fkey,
  drop constraint service_transactions_employee_id_fkey;
alter table public.transaction_items
  drop constraint transaction_items_transaction_id_fkey,
  drop constraint transaction_items_service_id_fkey;
alter table public.payments
  drop constraint payments_salon_id_fkey,
  drop constraint payments_transaction_id_fkey;
alter table public.audit_logs drop constraint audit_logs_salon_id_fkey;

alter table public.employees
  add constraint employees_salon_fk foreign key (salon_id)
    references public.salons(id) on delete restrict;
alter table public.commission_settings
  add constraint commission_settings_salon_fk foreign key (salon_id)
    references public.salons(id) on delete restrict,
  add constraint commission_settings_employee_salon_fk
    foreign key (employee_id, salon_id)
    references public.employees(id, salon_id) on delete restrict;
alter table public.attendance
  add constraint attendance_salon_fk foreign key (salon_id)
    references public.salons(id) on delete restrict,
  add constraint attendance_employee_salon_fk
    foreign key (employee_id, salon_id)
    references public.employees(id, salon_id) on delete restrict;
alter table public.services
  add constraint services_salon_fk foreign key (salon_id)
    references public.salons(id) on delete restrict;
alter table public.customers
  add constraint customers_salon_fk foreign key (salon_id)
    references public.salons(id) on delete restrict;
alter table public.service_transactions
  add constraint transactions_salon_fk foreign key (salon_id)
    references public.salons(id) on delete restrict,
  add constraint transactions_employee_salon_fk
    foreign key (employee_id, salon_id)
    references public.employees(id, salon_id) on delete restrict,
  add constraint transactions_customer_salon_fk
    foreign key (customer_id, salon_id)
    references public.customers(id, salon_id) on delete restrict;
alter table public.transaction_items
  add constraint transaction_items_transaction_salon_fk
    foreign key (transaction_id, salon_id)
    references public.service_transactions(id, salon_id) on delete restrict,
  add constraint transaction_items_service_salon_fk
    foreign key (service_id, salon_id)
    references public.services(id, salon_id) on delete restrict;
alter table public.payments
  add constraint payments_salon_fk foreign key (salon_id)
    references public.salons(id) on delete restrict,
  add constraint payments_transaction_salon_fk
    foreign key (transaction_id, salon_id)
    references public.service_transactions(id, salon_id) on delete restrict,
  add constraint payments_original_receipt_salon_fk
    foreign key (original_payment_id, salon_id, transaction_id)
    references public.payments(id, salon_id, transaction_id) on delete restrict;
alter table public.audit_logs
  add constraint audit_logs_salon_fk foreign key (salon_id)
    references public.salons(id) on delete restrict;
alter table public.profiles
  add constraint profiles_employee_salon_fk
    foreign key (employee_id, salon_id)
    references public.employees(id, salon_id) on delete restrict;

create index transaction_items_salon_transaction_idx
  on public.transaction_items(salon_id, transaction_id);
create index payments_salon_transaction_date_idx
  on public.payments(salon_id, transaction_id, payment_date);
create index payments_original_receipt_idx
  on public.payments(salon_id, original_payment_id)
  where original_payment_id is not null;
create index commission_settings_employee_effective_idx
  on public.commission_settings(salon_id, employee_id, effective_from desc);
create index commission_reversals_transaction_idx
  on public.commission_reversals(salon_id, transaction_id, created_at);
