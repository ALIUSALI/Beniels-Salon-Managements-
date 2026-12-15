alter table public.service_transactions
  add column amount_refunded numeric(12,2) not null default 0,
  add column commission_type text,
  add column commission_fixed_amount numeric(12,2),
  drop constraint service_transactions_payment_status_check,
  drop constraint service_transactions_amount_paid_le_charge,
  drop constraint service_transactions_balance_matches_paid,
  drop constraint service_transactions_status_matches_paid,
  add constraint service_transactions_payment_status_check
    check (payment_status in ('unpaid', 'partially_paid', 'paid', 'refunded')),
  add constraint transactions_refund_nonnegative
    check (amount_refunded >= 0 and amount_refunded <= amount_charged),
  add constraint transactions_paid_within_adjusted_charge
    check (amount_paid <= amount_charged - amount_refunded),
  add constraint transactions_balance_matches_ledger
    check (outstanding_balance = greatest(amount_charged - amount_refunded - amount_paid, 0)),
  add constraint transactions_status_matches_ledger
    check (
      (amount_charged > 0 and amount_refunded = amount_charged and payment_status = 'refunded')
      or (
        amount_refunded < amount_charged
        and amount_paid = 0
        and payment_status = 'unpaid'
      )
      or (
        amount_refunded < amount_charged
        and amount_paid > 0
        and amount_paid < amount_charged - amount_refunded
        and payment_status = 'partially_paid'
      )
      or (
        amount_refunded < amount_charged
        and amount_paid = amount_charged - amount_refunded
        and payment_status = 'paid'
      )
      or (
        amount_charged = 0
        and amount_refunded = 0
        and amount_paid = 0
        and payment_status = 'unpaid'
      )
    ),
  add constraint transactions_commission_type_valid
    check (commission_type is null or commission_type in ('percentage', 'fixed')),
  add constraint transactions_commission_fixed_nonnegative
    check (commission_fixed_amount is null or commission_fixed_amount >= 0);

alter table public.commission_settings
  add constraint commission_settings_effective_range_valid
    check (effective_to is null or effective_to >= effective_from);

do $$
begin
  if exists (
    select 1
    from public.commission_settings a
    join public.commission_settings b
      on a.salon_id = b.salon_id
     and a.employee_id is not distinct from b.employee_id
     and a.id < b.id
     and a.effective_from <= coalesce(b.effective_to, 'infinity'::date)
     and b.effective_from <= coalesce(a.effective_to, 'infinity'::date)
  ) then
    raise exception 'Overlapping commission settings exist; resolve them before applying financial_operations';
  end if;
end;
$$;

create or replace function public.write_audit_event(
  p_salon_id uuid,
  p_actor_id uuid,
  p_entity_type text,
  p_entity_id uuid,
  p_action text,
  p_before jsonb default null,
  p_after jsonb default null
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_audit_id uuid;
begin
  insert into public.audit_logs (
    salon_id, actor_id, entity_type, entity_id, action, before_data, after_data
  ) values (
    p_salon_id, p_actor_id, p_entity_type, p_entity_id, p_action, p_before, p_after
  )
  returning id into v_audit_id;
  return v_audit_id;
end;
$$;

create or replace function public.audit_operational_change()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_salon_id uuid;
  v_entity_id uuid;
begin
  if tg_op = 'DELETE' then
    v_salon_id := old.salon_id;
    v_entity_id := old.id;
  else
    v_salon_id := new.salon_id;
    v_entity_id := new.id;
  end if;

  perform public.write_audit_event(
    v_salon_id,
    auth.uid(),
    tg_table_name,
    v_entity_id,
    lower(tg_op),
    case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) else null end,
    case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) else null end
  );
  return new;
end;
$$;

create trigger employees_audit_change
after insert or update on public.employees
for each row execute function public.audit_operational_change();

create trigger services_audit_change
after insert or update on public.services
for each row execute function public.audit_operational_change();

create trigger attendance_audit_change
after insert or update on public.attendance
for each row execute function public.audit_operational_change();

create trigger customers_audit_change
after insert or update on public.customers
for each row execute function public.audit_operational_change();

create trigger commission_settings_audit_change
after insert or update on public.commission_settings
for each row execute function public.audit_operational_change();

create or replace function public.record_service_transaction(
  p_employee_id uuid,
  p_service_id uuid,
  p_amount_charged numeric,
  p_discount numeric,
  p_initial_payment numeric,
  p_initial_payment_method text,
  p_customer_id uuid,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_actor_id uuid := auth.uid();
  v_salon_id uuid := public.current_salon_id();
  v_role text := public.current_salon_role();
  v_employee_id uuid := public.current_employee_id();
  v_timezone text;
  v_service_name text;
  v_catalogue_price numeric(12,2);
  v_commission_date date;
  v_commission_type text;
  v_commission_rate integer;
  v_commission_fixed numeric(12,2);
  v_net_charge numeric(12,2);
  v_commission_amount numeric(12,2) := 0;
  v_payment_status text;
  v_transaction_id uuid;
  v_existing public.service_transactions%rowtype;
  v_existing_initial numeric(12,2);
  v_existing_initial_method text;
  v_initial_idempotency text;
begin
  if v_actor_id is null or v_salon_id is null then
    raise exception 'authenticated salon membership required';
  end if;
  if v_role not in ('owner', 'admin', 'manager', 'employee') then
    raise exception 'active salon role required';
  end if;
  if v_role = 'employee' and p_employee_id is distinct from v_employee_id then
    raise exception 'employees may only record their own services';
  end if;
  if p_idempotency_key is null
     or length(btrim(p_idempotency_key)) < 16
     or length(p_idempotency_key) > 128 then
    raise exception 'a valid idempotency key is required';
  end if;
  if p_amount_charged is null
     or p_amount_charged < 0
     or p_amount_charged > 9999999999.99
     or p_amount_charged <> round(p_amount_charged, 2) then
    raise exception 'invalid amount charged';
  end if;
  if p_discount is null
     or p_discount < 0
     or p_discount > p_amount_charged
     or p_discount <> round(p_discount, 2) then
    raise exception 'invalid discount';
  end if;
  v_net_charge := p_amount_charged - p_discount;
  if p_initial_payment is null
     or p_initial_payment < 0
     or p_initial_payment > v_net_charge
     or p_initial_payment <> round(p_initial_payment, 2) then
    raise exception 'initial payment must be between zero and the net amount charged';
  end if;
  if p_initial_payment > 0 and (
    p_initial_payment_method is null
    or p_initial_payment_method not in ('Cash', 'M-Pesa', 'Bank transfer', 'Other')
  ) then
    raise exception 'unsupported initial payment method';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_salon_id::text || ':' || p_idempotency_key, 0));
  select t.* into v_existing
  from public.service_transactions t
  where t.salon_id = v_salon_id
    and t.idempotency_key = p_idempotency_key;

  if found then
    v_initial_idempotency := 'initial:' || p_idempotency_key;
    select p.amount into v_existing_initial
    from public.payments p
    where p.salon_id = v_salon_id
      and p.idempotency_key = v_initial_idempotency
      and p.entry_type = 'receipt';
    select p.payment_method into v_existing_initial_method
    from public.payments p
    where p.salon_id = v_salon_id
      and p.idempotency_key = v_initial_idempotency
      and p.entry_type = 'receipt';
    if v_existing.employee_id is distinct from p_employee_id
       or v_existing.customer_id is distinct from p_customer_id
       or v_existing.discount is distinct from p_discount
       or v_existing.amount_charged is distinct from v_net_charge
       or exists (
         select 1 from public.transaction_items ti
         where ti.transaction_id = v_existing.id
           and ti.service_id = p_service_id
       ) is false
       or coalesce(v_existing_initial, 0) is distinct from p_initial_payment
       or (
         p_initial_payment > 0
         and v_existing_initial_method is distinct from p_initial_payment_method
       ) then
      raise exception 'idempotency key was already used with different transaction data';
    end if;
    return v_existing.id;
  end if;

  select s.timezone into v_timezone
  from public.salons s
  where s.id = v_salon_id;
  if v_timezone is null then
    raise exception 'salon not found';
  end if;

  if not exists (
    select 1 from public.employees e
    where e.id = p_employee_id
      and e.salon_id = v_salon_id
      and e.employment_status = 'active'
  ) then
    raise exception 'active employee in this salon required';
  end if;
  select s.name, s.catalogue_price
  into v_service_name, v_catalogue_price
  from public.services s
  where s.id = p_service_id
    and s.salon_id = v_salon_id
    and s.is_active;
  if not found then
    raise exception 'active service in this salon required';
  end if;
  if p_customer_id is not null and not exists (
    select 1 from public.customers c
    where c.id = p_customer_id and c.salon_id = v_salon_id
  ) then
    raise exception 'customer must belong to this salon';
  end if;

  v_commission_date := (now() at time zone v_timezone)::date;
  select cs.type, cs.percentage_basis_points, cs.fixed_amount
  into v_commission_type, v_commission_rate, v_commission_fixed
  from public.commission_settings cs
  where cs.salon_id = v_salon_id
    and (cs.employee_id = p_employee_id or cs.employee_id is null)
    and cs.effective_from <= v_commission_date
    and (cs.effective_to is null or cs.effective_to >= v_commission_date)
  order by (cs.employee_id is not null) desc, cs.effective_from desc
  limit 1;

  if found then
    if v_commission_type = 'percentage' then
      v_commission_amount := round(v_net_charge * v_commission_rate / 10000, 2);
    else
      v_commission_amount := least(v_net_charge, v_commission_fixed);
    end if;
  else
    v_commission_type := null;
    v_commission_rate := null;
    v_commission_fixed := null;
  end if;
  v_commission_amount := least(v_net_charge, coalesce(v_commission_amount, 0));

  v_payment_status := case
    when p_initial_payment <= 0 then 'unpaid'
    when p_initial_payment < v_net_charge then 'partially_paid'
    else 'paid'
  end;

  insert into public.service_transactions (
    salon_id, transaction_reference, idempotency_key, customer_id, employee_id,
    amount_charged, discount, amount_paid,     outstanding_balance, payment_status,
    commission_type, commission_rate_basis_points, commission_fixed_amount,
    commission_amount, salon_share, created_by
  ) values (
    v_salon_id,
    'SVC-' || upper(replace(gen_random_uuid()::text, '-', '')),
    p_idempotency_key,
    p_customer_id,
    p_employee_id,
    v_net_charge,
    p_discount,
    p_initial_payment,
    v_net_charge - p_initial_payment,
    v_payment_status,
    v_commission_type,
    v_commission_rate,
    v_commission_fixed,
    v_commission_amount,
    v_net_charge - v_commission_amount,
    v_actor_id
  )
  returning id into v_transaction_id;

  insert into public.transaction_items (
    salon_id, transaction_id, service_id, service_name, catalogue_price,
    original_price, discount, amount_charged
  ) values (
    v_salon_id, v_transaction_id, p_service_id, v_service_name, v_catalogue_price,
    p_amount_charged, p_discount, v_net_charge
  );

  if p_initial_payment > 0 then
    v_initial_idempotency := 'initial:' || p_idempotency_key;
    insert into public.payments (
      salon_id, transaction_id, payment_reference, amount, payment_method,
      notes, created_by, entry_type, idempotency_key
    ) values (
      v_salon_id, v_transaction_id,
      'PAY-' || upper(replace(gen_random_uuid()::text, '-', '')),
      p_initial_payment, p_initial_payment_method, 'Initial service payment', v_actor_id,
      'receipt', v_initial_idempotency
    );
  end if;

  perform public.write_audit_event(
    v_salon_id,
    v_actor_id,
    'service_transaction',
    v_transaction_id,
    'recorded',
    null,
    jsonb_build_object(
      'amount_charged', v_net_charge,
      'discount', p_discount,
      'initial_payment', p_initial_payment,
      'commission_amount', v_commission_amount,
      'salon_share', v_net_charge - v_commission_amount
    )
  );
  return v_transaction_id;
end;
$$;

create or replace function public.record_receipt(
  p_transaction_id uuid,
  p_amount numeric,
  p_payment_method text,
  p_idempotency_key text,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_actor_id uuid := auth.uid();
  v_salon_id uuid := public.current_salon_id();
  v_transaction public.service_transactions%rowtype;
  v_existing public.payments%rowtype;
  v_payment_id uuid;
begin
  if v_actor_id is null or v_salon_id is null then
    raise exception 'authenticated salon membership required';
  end if;
  if p_idempotency_key is null
     or length(btrim(p_idempotency_key)) < 16
     or length(p_idempotency_key) > 128 then
    raise exception 'a valid idempotency key is required';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount > 9999999999.99
     or p_amount <> round(p_amount, 2) then
    raise exception 'payment must be a positive amount with at most two decimals';
  end if;
  if p_payment_method is null or p_payment_method not in ('Cash', 'M-Pesa', 'Bank transfer', 'Other') then
    raise exception 'unsupported payment method';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_salon_id::text || ':' || p_idempotency_key, 0));
  select p.* into v_existing
  from public.payments p
  where p.salon_id = v_salon_id and p.idempotency_key = p_idempotency_key;
  if found then
    if not public.can_operate_transaction(v_existing.transaction_id) then
      raise exception 'not authorized to collect payment for this transaction';
    end if;
    if v_existing.transaction_id is distinct from p_transaction_id
       or v_existing.amount is distinct from p_amount
       or v_existing.payment_method is distinct from p_payment_method
       or v_existing.notes is distinct from nullif(btrim(p_notes), '')
       or v_existing.entry_type <> 'receipt' then
      raise exception 'idempotency key was already used with different payment data';
    end if;
    return v_existing.id;
  end if;

  select t.* into v_transaction
  from public.service_transactions t
  where t.id = p_transaction_id and t.salon_id = v_salon_id
  for update;
  if not found then
    raise exception 'transaction not found in this salon';
  end if;
  if not public.can_operate_transaction(v_transaction.id) then
    raise exception 'not authorized to collect payment for this transaction';
  end if;
  if p_amount > v_transaction.outstanding_balance then
    raise exception 'payment exceeds the outstanding balance';
  end if;

  insert into public.payments (
    salon_id, transaction_id, payment_reference, amount, payment_method,
    notes, created_by, entry_type, idempotency_key
  ) values (
    v_salon_id, p_transaction_id,
    'PAY-' || upper(replace(gen_random_uuid()::text, '-', '')),
    p_amount, p_payment_method, nullif(btrim(p_notes), ''), v_actor_id,
    'receipt', p_idempotency_key
  )
  returning id into v_payment_id;

  update public.service_transactions
  set
    amount_paid = amount_paid + p_amount,
    outstanding_balance = greatest(amount_charged - amount_refunded - (amount_paid + p_amount), 0),
    payment_status = case
      when amount_refunded = amount_charged and amount_charged > 0 then 'refunded'
      when amount_paid + p_amount <= 0 then 'unpaid'
      when amount_paid + p_amount < amount_charged - amount_refunded then 'partially_paid'
      else 'paid'
    end,
    updated_at = now()
  where id = p_transaction_id;

  perform public.write_audit_event(
    v_salon_id, v_actor_id, 'payment', v_payment_id, 'receipt_recorded',
    null, jsonb_build_object('transaction_id', p_transaction_id, 'amount', p_amount, 'method', p_payment_method)
  );
  return v_payment_id;
end;
$$;

create or replace function public.record_refund(
  p_original_payment_id uuid,
  p_amount numeric,
  p_idempotency_key text,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_actor_id uuid := auth.uid();
  v_salon_id uuid := public.current_salon_id();
  v_transaction_id uuid;
  v_transaction public.service_transactions%rowtype;
  v_original public.payments%rowtype;
  v_existing public.payments%rowtype;
  v_refund_id uuid;
  v_refunded_against_receipt numeric(12,2);
  v_total_refunded numeric(12,2);
  v_adjusted_charge numeric(12,2);
  v_net_paid numeric(12,2);
  v_prior_reversals numeric(12,2);
  v_reversal_target numeric(12,2);
  v_reversal_amount numeric(12,2);
  v_outstanding numeric(12,2);
  v_status text;
  v_reason text := btrim(p_reason);
begin
  if v_actor_id is null or v_salon_id is null then
    raise exception 'authenticated salon membership required';
  end if;
  if not public.has_salon_role(array['owner', 'admin']) then
    raise exception 'owner or admin role required to issue refunds';
  end if;
  if p_idempotency_key is null
     or length(btrim(p_idempotency_key)) < 16
     or length(p_idempotency_key) > 128 then
    raise exception 'a valid idempotency key is required';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount > 9999999999.99
     or p_amount <> round(p_amount, 2) then
    raise exception 'refund must be a positive amount with at most two decimals';
  end if;
  if v_reason is null or length(v_reason) < 3 or length(v_reason) > 500 then
    raise exception 'a refund reason between 3 and 500 characters is required';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_salon_id::text || ':' || p_idempotency_key, 0));
  select p.* into v_existing
  from public.payments p
  where p.salon_id = v_salon_id and p.idempotency_key = p_idempotency_key;
  if found then
    if v_existing.entry_type <> 'refund'
       or v_existing.original_payment_id is distinct from p_original_payment_id
       or v_existing.amount is distinct from p_amount
       or v_existing.notes is distinct from v_reason then
      raise exception 'idempotency key was already used with different refund data';
    end if;
    return v_existing.id;
  end if;

  select p.transaction_id into v_transaction_id
  from public.payments p
  where p.id = p_original_payment_id
    and p.salon_id = v_salon_id
    and p.entry_type = 'receipt';
  if not found then
    raise exception 'original receipt not found in this salon';
  end if;

  select t.* into v_transaction
  from public.service_transactions t
  where t.id = v_transaction_id and t.salon_id = v_salon_id
  for update;
  if not found then
    raise exception 'transaction not found in this salon';
  end if;

  select p.* into v_original
  from public.payments p
  where p.id = p_original_payment_id
    and p.transaction_id = v_transaction_id
    and p.salon_id = v_salon_id
    and p.entry_type = 'receipt'
  for update;
  if not found then
    raise exception 'original receipt is invalid';
  end if;

  select coalesce(sum(p.amount), 0) into v_refunded_against_receipt
  from public.payments p
  where p.original_payment_id = p_original_payment_id
    and p.entry_type = 'refund';
  if p_amount > v_original.amount - v_refunded_against_receipt then
    raise exception 'refund exceeds the remaining amount of the original receipt';
  end if;
  if p_amount > v_transaction.amount_paid then
    raise exception 'refund exceeds the net amount currently collected';
  end if;
  if p_amount > v_transaction.amount_charged - v_transaction.amount_refunded then
    raise exception 'cumulative refunds cannot exceed the service charge';
  end if;

  insert into public.payments (
    salon_id, transaction_id, payment_reference, amount, payment_method,
    notes, created_by, entry_type, idempotency_key, original_payment_id
  ) values (
    v_salon_id, v_transaction_id,
    'REF-' || upper(replace(gen_random_uuid()::text, '-', '')),
    p_amount, 'Refund', v_reason, v_actor_id, 'refund',
    p_idempotency_key, p_original_payment_id
  )
  returning id into v_refund_id;

  select
    coalesce(sum(case when p.entry_type = 'receipt' then p.amount else -p.amount end), 0),
    coalesce(sum(case when p.entry_type = 'refund' then p.amount else 0 end), 0)
  into v_net_paid, v_total_refunded
  from public.payments p
  where p.transaction_id = v_transaction_id;

  select coalesce(sum(cr.amount), 0) into v_prior_reversals
  from public.commission_reversals cr
  where cr.transaction_id = v_transaction_id;

  if v_transaction.amount_charged > 0 then
    v_reversal_target := least(
      v_transaction.commission_amount,
      round(v_transaction.commission_amount * v_total_refunded / v_transaction.amount_charged, 2)
    );
  else
    v_reversal_target := 0;
  end if;
  v_reversal_amount := greatest(v_reversal_target - v_prior_reversals, 0);
  if v_prior_reversals + v_reversal_amount > v_transaction.commission_amount then
    raise exception 'cumulative commission reversal cannot exceed original commission';
  end if;

  insert into public.commission_reversals (
    salon_id, transaction_id, refund_payment_id, amount, created_by, reason
  ) values (
    v_salon_id, v_transaction_id, v_refund_id, v_reversal_amount, v_actor_id, v_reason
  );

  v_adjusted_charge := v_transaction.amount_charged - v_total_refunded;
  v_outstanding := greatest(v_adjusted_charge - v_net_paid, 0);
  v_status := case
    when v_adjusted_charge = 0 and v_transaction.amount_charged > 0 then 'refunded'
    when v_net_paid <= 0 then 'unpaid'
    when v_net_paid < v_adjusted_charge then 'partially_paid'
    else 'paid'
  end;

  update public.service_transactions
  set amount_paid = v_net_paid,
      amount_refunded = v_total_refunded,
      outstanding_balance = v_outstanding,
      payment_status = v_status,
      updated_at = now()
  where id = v_transaction_id;

  perform public.write_audit_event(
    v_salon_id, v_actor_id, 'payment', v_refund_id, 'refund_recorded',
    null, jsonb_build_object(
      'transaction_id', v_transaction_id,
      'original_payment_id', p_original_payment_id,
      'amount', p_amount,
      'reason', v_reason,
      'commission_reversal', v_reversal_amount,
      'cumulative_commission_reversed', v_prior_reversals + v_reversal_amount
    )
  );
  return v_refund_id;
end;
$$;

create or replace function public.save_commission_setting(
  p_employee_id uuid,
  p_type text,
  p_percentage_basis_points integer,
  p_fixed_amount numeric,
  p_effective_from date
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_actor_id uuid := auth.uid();
  v_salon_id uuid := public.current_salon_id();
  v_new_id uuid;
  v_fixed_amount numeric(12,2);
begin
  if not public.has_salon_role(array['owner', 'admin']) then
    raise exception 'owner or admin role required';
  end if;
  if p_type is null or p_type not in ('percentage', 'fixed') then
    raise exception 'commission type must be percentage or fixed';
  end if;
  if p_effective_from is null then
    raise exception 'effective date is required';
  end if;
  if p_employee_id is not null and not exists (
    select 1 from public.employees e
    where e.id = p_employee_id
      and e.salon_id = v_salon_id
      and e.employment_status = 'active'
  ) then
    raise exception 'active employee in this salon required';
  end if;
  if p_type = 'percentage' then
    if p_percentage_basis_points is null
       or p_percentage_basis_points < 0
       or p_percentage_basis_points > 10000
       or p_fixed_amount is not null then
      raise exception 'invalid percentage commission settings';
    end if;
  else
    if p_fixed_amount is null
       or p_fixed_amount < 0
       or p_fixed_amount > 9999999999.99
       or p_fixed_amount <> round(p_fixed_amount, 2)
       or p_percentage_basis_points is not null then
      raise exception 'invalid fixed commission settings';
    end if;
    v_fixed_amount := p_fixed_amount;
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(v_salon_id::text || ':commission:' || coalesce(p_employee_id::text, 'default'), 0)
  );

  update public.commission_settings cs
  set effective_to = p_effective_from - 1
  where cs.salon_id = v_salon_id
    and cs.employee_id is not distinct from p_employee_id
    and cs.effective_from < p_effective_from
    and (cs.effective_to is null or cs.effective_to >= p_effective_from);

  if exists (
    select 1 from public.commission_settings cs
    where cs.salon_id = v_salon_id
      and cs.employee_id is not distinct from p_employee_id
      and cs.effective_from <= coalesce(cs.effective_to, 'infinity'::date)
      and p_effective_from <= coalesce(cs.effective_to, 'infinity'::date)
      and cs.effective_from >= p_effective_from
  ) then
    raise exception 'new effective date overlaps an existing future commission arrangement';
  end if;

  insert into public.commission_settings (
    salon_id, employee_id, type, basis, percentage_basis_points,
    fixed_amount, effective_from
  ) values (
    v_salon_id, p_employee_id, p_type, 'amount_charged',
    p_percentage_basis_points, v_fixed_amount, p_effective_from
  )
  returning id into v_new_id;
  return v_new_id;
end;
$$;

-- This old RPC did not require a stable idempotency key or write an audit
-- record. It was revoked in access_onboarding and remains disabled.
revoke all on function public.record_payment(uuid, numeric, text, text, text)
from public, anon, authenticated;

revoke all on function public.write_audit_event(uuid, uuid, text, uuid, text, jsonb, jsonb)
from public, anon, authenticated;
revoke all on function public.audit_operational_change()
from public, anon, authenticated;
revoke all on function public.record_service_transaction(uuid, uuid, numeric, numeric, numeric, text, uuid, text)
from public, anon;
revoke all on function public.record_receipt(uuid, numeric, text, text, text)
from public, anon;
revoke all on function public.record_refund(uuid, numeric, text, text)
from public, anon;
revoke all on function public.save_commission_setting(uuid, text, integer, numeric, date)
from public, anon;

grant execute on function public.record_service_transaction(uuid, uuid, numeric, numeric, numeric, text, uuid, text)
to authenticated;
grant execute on function public.record_receipt(uuid, numeric, text, text, text)
to authenticated;
grant execute on function public.record_refund(uuid, numeric, text, text)
to authenticated;
grant execute on function public.save_commission_setting(uuid, text, integer, numeric, date)
to authenticated;
