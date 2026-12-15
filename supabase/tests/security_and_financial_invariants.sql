create extension if not exists pgtap with schema extensions;

begin;

select plan(80);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('00000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'owner-pgtap@example.invalid', '', now(), '{"provider":"email","providers":["email"]}', '{"full_name":"Test Owner"}', now(), now()),
  ('00000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'admin-pgtap@example.invalid', '', now(), '{"provider":"email","providers":["email"]}', '{"full_name":"Test Admin"}', now(), now()),
  ('00000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'manager-pgtap@example.invalid', '', now(), '{"provider":"email","providers":["email"]}', '{"full_name":"Test Manager"}', now(), now()),
  ('00000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'employee-pgtap@example.invalid', '', now(), '{"provider":"email","providers":["email"]}', '{"full_name":"Test Employee"}', now(), now()),
  ('00000000-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 'cross-salon-pgtap@example.invalid', '', now(), '{"provider":"email","providers":["email"]}', '{"full_name":"Other Salon Employee"}', now(), now());

insert into public.salons (id, name)
values ('10000000-0000-0000-0000-000000000002', 'Other pgTAP Salon');

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

select lives_ok(
  $$select public.register_salon('Primary pgTAP Salon')$$,
  'verified unassigned user can register a salon'
);
select is(
  (select role from public.profiles where id = '00000000-0000-0000-0000-000000000001'),
  'owner'::text,
  'salon registration assigns its caller the owner role'
);

reset role;

insert into public.employees (id, salon_id, full_name)
select employee.id, profile.salon_id, employee.full_name
from (
  values
    ('20000000-0000-0000-0000-000000000001'::uuid, '00000000-0000-0000-0000-000000000003'::uuid, 'Test Manager'),
    ('20000000-0000-0000-0000-000000000002'::uuid, '00000000-0000-0000-0000-000000000004'::uuid, 'Test Employee')
) as employee(id, user_id, full_name)
join public.profiles profile on profile.id = '00000000-0000-0000-0000-000000000001';

insert into public.employees (id, salon_id, full_name)
values (
  '20000000-0000-0000-0000-000000000005',
  '10000000-0000-0000-0000-000000000002',
  'Other Salon Employee'
);

insert into public.services (id, salon_id, name, catalogue_price)
select '30000000-0000-0000-0000-000000000001', salon_id, 'Test Service', 1000
from public.profiles
where id = '00000000-0000-0000-0000-000000000001';

insert into public.services (id, salon_id, name, catalogue_price)
values ('30000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', 'Other Salon Service', 100);

insert into public.customers (id, salon_id, full_name)
select '40000000-0000-0000-0000-000000000001', salon_id, 'Primary Salon Customer'
from public.profiles
where id = '00000000-0000-0000-0000-000000000001';

insert into public.customers (id, salon_id, full_name)
values ('40000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', 'Other Salon Customer');

insert into public.commission_settings (
  salon_id, employee_id, type, basis, percentage_basis_points, effective_from
)
select salon_id, '20000000-0000-0000-0000-000000000002', 'percentage', 'amount_charged', 4000, current_date - 1
from public.profiles
where id = '00000000-0000-0000-0000-000000000001';

update public.profiles
set salon_id = '10000000-0000-0000-0000-000000000002',
    employee_id = '20000000-0000-0000-0000-000000000005',
    role = 'employee'
where id = '00000000-0000-0000-0000-000000000005';

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

select lives_ok(
  $$select public.assign_salon_member('admin-pgtap@example.invalid', null, 'admin')$$,
  'owner can assign a verified administrator'
);
select is(
  (select role from public.profiles where id = '00000000-0000-0000-0000-000000000002'),
  'admin'::text,
  'assigned administrator receives the intended role'
);
select lives_ok(
  $$select public.assign_salon_member('manager-pgtap@example.invalid', '20000000-0000-0000-0000-000000000001', 'manager')$$,
  'owner can assign an active employee as manager'
);
select lives_ok(
  $$select public.assign_salon_member('employee-pgtap@example.invalid', '20000000-0000-0000-0000-000000000002', 'employee')$$,
  'owner can assign an active employee account'
);
select throws_ok(
  $$select public.assign_salon_member('admin-pgtap@example.invalid', null, 'owner')$$,
  'P0001',
  'only owner registration can establish an owner',
  'membership assignment cannot create another owner'
);
select throws_ok(
  $$select public.change_salon_member_role(auth.uid(), 'admin', null)$$,
  'P0001',
  'you cannot assign a role to yourself',
  'an owner cannot elevate their own role through the membership RPC'
);

select is(
  (select count(*) from public.customers where salon_id = (select salon_id from public.profiles where id = auth.uid())),
  1::bigint,
  'owner can read customers in their own salon'
);
select is(
  (select count(*) from public.customers where id = '40000000-0000-0000-0000-000000000002'),
  0::bigint,
  'owner cannot read another salon customer'
);

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000002', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
select is(
  (select count(*) from public.customers where id = '40000000-0000-0000-0000-000000000001'),
  1::bigint,
  'administrator can read tenant customers'
);
select is(
  (select count(*) from public.customers where id = '40000000-0000-0000-0000-000000000002'),
  0::bigint,
  'administrator cannot read another salon customer'
);

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000003', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
select is(
  (select count(*) from public.customers where id = '40000000-0000-0000-0000-000000000001'),
  1::bigint,
  'manager can read tenant customers'
);
select is(
  (select count(*) from public.employees where salon_id = (select salon_id from public.profiles where id = auth.uid())),
  2::bigint,
  'manager can read all employees in their salon'
);
select lives_ok(
  $$select public.record_service_transaction(
    '20000000-0000-0000-0000-000000000001',
    '30000000-0000-0000-0000-000000000001',
    1000, 0, 0, null, '40000000-0000-0000-0000-000000000001',
    'manager-service-key-0001'
  )$$,
  'manager can create a tenant-scoped service transaction'
);

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000004', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
select is(
  (select count(*) from public.customers),
  0::bigint,
  'employee cannot read customer records'
);
select is(
  (select count(*) from public.employees where id = '20000000-0000-0000-0000-000000000002'),
  1::bigint,
  'employee can read their own employee record'
);
select is(
  (select count(*) from public.employees where id = '20000000-0000-0000-0000-000000000001'),
  0::bigint,
  'employee cannot read another employee record'
);
select throws_ok(
  $$select public.assign_salon_member('admin-pgtap@example.invalid', null, 'admin')$$,
  'P0001',
  'owner or admin role required',
  'employee cannot assign administrator privileges'
);
select throws_ok(
  $$select public.register_salon('Unauthorized Second Salon')$$,
  'P0001',
  'this account is already assigned to a salon',
  'assigned employee cannot claim a new salon'
);
select lives_ok(
  $$select public.record_service_transaction(
    '20000000-0000-0000-0000-000000000002',
    '30000000-0000-0000-0000-000000000001',
    1000, 0, 500, 'Cash', '40000000-0000-0000-0000-000000000001',
    'employee-service-key-0001'
  )$$,
  'employee can record their own service and initial payment'
);
select lives_ok(
  $$select public.record_service_transaction(
    '20000000-0000-0000-0000-000000000002',
    '30000000-0000-0000-0000-000000000001',
    1000, 0, 500, 'Cash', '40000000-0000-0000-0000-000000000001',
    'employee-service-key-0001'
  )$$,
  'repeating an identical transaction request is idempotent'
);
select is(
  (select count(*) from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
  1::bigint,
  'idempotent transaction request does not duplicate the transaction'
);
select is(
  (select count(*) from public.payments where idempotency_key = 'initial:employee-service-key-0001'),
  1::bigint,
  'initial payment is written exactly once'
);
select is(
  (select commission_amount from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
  400::numeric,
  'commission snapshot is calculated from the original service charge'
);
select is(
  (select count(*) from public.transaction_items where transaction_id = (
    select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'
  )),
  1::bigint,
  'transaction item is created atomically with its transaction'
);
select throws_ok(
  $$select public.record_service_transaction(
    '20000000-0000-0000-0000-000000000001',
    '30000000-0000-0000-0000-000000000001',
    1000, 0, 0, null, null, 'employee-other-staff-key-0001'
  )$$,
  'P0001',
  'employees may only record their own services',
  'employee cannot create a transaction for another employee'
);
select lives_ok(
  $$select public.record_receipt(
    (select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
    200, 'Cash', 'employee-receipt-key-0001', 'Second installment'
  )$$,
  'employee can record a receipt for their own transaction'
);
select lives_ok(
  $$select public.record_receipt(
    (select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
    300, 'M-Pesa', 'employee-receipt-key-0002', 'Final installment'
  )$$,
  'employee can record a further partial receipt'
);
select is(
  (select amount_paid from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
  1000::numeric,
  'transaction paid amount tracks the receipt ledger'
);
select lives_ok(
  $$select public.record_receipt(
    (select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
    200, 'Cash', 'employee-receipt-key-0001', 'Second installment'
  )$$,
  'repeating an identical receipt request is idempotent'
);
select is(
  (select count(*) from public.payments where idempotency_key = 'employee-receipt-key-0001'),
  1::bigint,
  'idempotent receipt does not duplicate payment history'
);
select throws_ok(
  $$select public.record_receipt(
    (select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
    201, 'Cash', 'employee-receipt-key-0001', 'Changed installment'
  )$$,
  'P0001',
  'idempotency key was already used with different payment data',
  'receipt idempotency key cannot be reused with different values'
);
select throws_ok(
  $$select public.record_receipt(
    (select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
    1, 'Cash', 'employee-receipt-key-overpay-001', null
  )$$,
  'P0001',
  'payment exceeds the outstanding balance',
  'receipt cannot exceed the remaining balance'
);
select is(
  (select count(*) from public.service_transactions where idempotency_key = 'manager-service-key-0001'),
  0::bigint,
  'employee cannot read another employee transaction'
);
select throws_ok(
  $$select public.record_refund(
    (select id from public.payments where idempotency_key = 'initial:employee-service-key-0001'),
    500, 'employee-refund-key-0001', 'Unauthorized refund'
  )$$,
  'P0001',
  'owner or admin role required to issue refunds',
  'employee cannot issue refunds'
);

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000003', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
select is(
  (select count(*) from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
  1::bigint,
  'manager can see tenant-wide transaction history'
);
select is(
  (select count(*) from public.payments where idempotency_key = 'employee-receipt-key-0001'),
  1::bigint,
  'manager can see tenant-wide payment history'
);
select throws_ok(
  $$select public.record_refund(
    (select id from public.payments where idempotency_key = 'initial:employee-service-key-0001'),
    500, 'manager-refund-key-0001', 'Unauthorized refund'
  )$$,
  'P0001',
  'owner or admin role required to issue refunds',
  'manager cannot issue refunds'
);

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
update public.employees
set employment_status = 'inactive'
where id = '20000000-0000-0000-0000-000000000001';

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000003', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
select is(
  public.current_salon_id(),
  null::uuid,
  'inactive manager has no active salon membership'
);
select is(
  (select count(*) from public.customers),
  0::bigint,
  'inactive manager cannot read salon customers'
);
select is(
  (select count(*) from public.employees),
  0::bigint,
  'inactive manager cannot read salon employees'
);
select is(
  (select count(*) from public.services),
  0::bigint,
  'inactive manager cannot read salon services'
);
select is(
  (select count(*) from public.service_transactions),
  0::bigint,
  'inactive manager cannot read salon transactions'
);
select is(
  (select count(*) from public.payments),
  0::bigint,
  'inactive manager cannot read salon payments'
);
select throws_ok(
  $$select public.record_receipt(
    (select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
    1, 'inactive-manager-receipt-001', 'Cash', null
  )$$,
  'P0001',
  'authenticated salon membership required',
  'inactive manager cannot record a receipt'
);

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
update public.employees
set employment_status = 'inactive'
where id = '20000000-0000-0000-0000-000000000002';

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000004', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
select is(
  public.current_salon_id(),
  null::uuid,
  'inactive employee has no active salon membership'
);
select is(
  (select count(*) from public.service_transactions),
  0::bigint,
  'inactive employee cannot read transactions'
);
select is(
  (select count(*) from public.payments),
  0::bigint,
  'inactive employee cannot read payments'
);
select throws_ok(
  $$select public.record_receipt(
    (select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
    1, 'inactive-employee-receipt-001', 'Cash', null
  )$$,
  'P0001',
  'authenticated salon membership required',
  'inactive employee cannot record a receipt'
);
select throws_ok(
  $$select public.record_service_transaction(
    '20000000-0000-0000-0000-000000000002',
    '30000000-0000-0000-0000-000000000001',
    1000, 0, 0, null, null, 'inactive-employee-service-001'
  )$$,
  'P0001',
  'authenticated salon membership required',
  'inactive employee cannot create a transaction'
);

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000005', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000005","role":"authenticated"}', true);
select lives_ok(
  $$select public.record_service_transaction(
    '20000000-0000-0000-0000-000000000005',
    '30000000-0000-0000-0000-000000000002',
    100, 0, 100, 'Cash', '40000000-0000-0000-0000-000000000002',
    'other-salon-service-key-001'
  )$$,
  'second salon employee can create a transaction within their own tenant'
);

reset role;
select set_config(
  'test.cross_salon_receipt_id',
  (select id::text from public.payments where idempotency_key = 'initial:other-salon-service-key-001'),
  true
);
set local role authenticated;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
select is(
  (select count(*) from public.service_transactions where idempotency_key = 'other-salon-service-key-001'),
  0::bigint,
  'tenant cannot read another salon transaction'
);
select throws_ok(
  $$select public.record_receipt(
    (select id from public.service_transactions where idempotency_key = 'other-salon-service-key-001'),
    1, 'cross-salon-receipt-key-001', 'Cash', null
  )$$,
  'P0001',
  'transaction not found in this salon',
  'tenant cannot record a receipt against another salon transaction'
);
select throws_ok(
  $$select public.record_refund(
    current_setting('test.cross_salon_receipt_id')::uuid,
    1, 'cross-salon-refund-key-001', 'Unauthorized cross-salon refund'
  )$$,
  'P0001',
  'original receipt not found in this salon',
  'tenant cannot refund another salon receipt'
);
select lives_ok(
  $$select public.record_refund(
    (select id from public.payments where idempotency_key = 'initial:employee-service-key-0001'),
    500, 'owner-refund-key-0001', 'Approved partial refund'
  )$$,
  'owner can record a refund against a receipt in their salon'
);
select is(
  (select amount from public.commission_reversals where refund_payment_id = (
    select id from public.payments where idempotency_key = 'owner-refund-key-0001'
  )),
  200::numeric,
  'KSh 500 refund reverses 50 percent of the original KSh 400 commission'
);
select is(
  (select amount_refunded from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
  500::numeric,
  'partial refund is reflected on the transaction'
);
select lives_ok(
  $$select public.record_refund(
    (select id from public.payments where idempotency_key = 'initial:employee-service-key-0001'),
    500, 'owner-refund-key-0001', 'Approved partial refund'
  )$$,
  'repeating an identical refund request is idempotent'
);
select is(
  (select count(*) from public.payments where idempotency_key = 'owner-refund-key-0001'),
  1::bigint,
  'idempotent refund does not duplicate the refund payment'
);
select lives_ok(
  $$select public.record_refund(
    (select id from public.payments where idempotency_key = 'employee-receipt-key-0002'),
    250, 'owner-refund-key-0002', 'Second partial refund'
  )$$,
  'owner can refund part of a later receipt'
);
select is(
  (select sum(amount) from public.commission_reversals where transaction_id = (
    select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'
  )),
  300::numeric,
  'cumulative commission reversal follows the proportional refund amount'
);
select throws_ok(
  $$select public.record_refund(
    (select id from public.payments where idempotency_key = 'initial:employee-service-key-0001'),
    1, 'owner-refund-over-original-001', 'Excess refund'
  )$$,
  'P0001',
  'refund exceeds the remaining amount of the original receipt',
  'refund cannot exceed the unrefunded balance of its original receipt'
);
select lives_ok(
  $$select public.record_refund(
    (select id from public.payments where idempotency_key = 'employee-receipt-key-0002'),
    50, 'owner-refund-key-0003', 'Third partial refund'
  )$$,
  'owner can refund the remaining portion of that receipt'
);
select lives_ok(
  $$select public.record_refund(
    (select id from public.payments where idempotency_key = 'employee-receipt-key-0001'),
    200, 'owner-refund-key-0004', 'Final refund'
  )$$,
  'owner can finish refunding the remaining receipts'
);
select is(
  (select amount_refunded from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
  1000::numeric,
  'cumulative refund cannot exceed the original service charge'
);
select is(
  (select payment_status from public.service_transactions where idempotency_key = 'employee-service-key-0001'),
  'refunded'::text,
  'fully refunded transaction receives the refunded status'
);
select is(
  (select sum(amount) from public.commission_reversals where transaction_id = (
    select id from public.service_transactions where idempotency_key = 'employee-service-key-0001'
  )),
  400::numeric,
  'cumulative commission reversal is capped at the original commission snapshot'
);
select throws_ok(
  $$insert into public.commission_reversals (
    salon_id, transaction_id, refund_payment_id, amount, reason
  )
  select salon_id, transaction_id, refund_payment_id, amount, reason
  from public.commission_reversals
  where refund_payment_id = (select id from public.payments where idempotency_key = 'owner-refund-key-0001')$$,
  '42501',
  'permission denied for table commission_reversals',
  'authenticated clients cannot directly insert commission reversals'
);

reset role;

select is(
  (select count(*)
   from (values
     ('public.service_transactions', 'INSERT'),
     ('public.service_transactions', 'UPDATE'),
     ('public.service_transactions', 'DELETE'),
     ('public.transaction_items', 'INSERT'),
     ('public.transaction_items', 'UPDATE'),
     ('public.transaction_items', 'DELETE'),
     ('public.payments', 'INSERT'),
     ('public.payments', 'UPDATE'),
     ('public.payments', 'DELETE'),
     ('public.commission_reversals', 'INSERT'),
     ('public.commission_reversals', 'UPDATE'),
     ('public.commission_reversals', 'DELETE')
   ) as grants(table_name, privilege)
   where has_table_privilege('authenticated', table_name, privilege)),
  0::bigint,
  'authenticated clients cannot directly mutate financial records or commission reversals'
);
select is(
  (select count(*) from pg_catalog.pg_class
   where oid in (
     'public.profiles'::regclass,
     'public.service_transactions'::regclass,
     'public.transaction_items'::regclass,
     'public.payments'::regclass,
     'public.commission_reversals'::regclass
   )
   and relrowsecurity),
  5::bigint,
  'RLS is enabled on profiles and all financial tables'
);
select is(
  (select count(*) from (values ('transaction_items'), ('payments')) as target(table_name)
   where has_table_privilege('authenticated', 'public.' || table_name, 'INSERT')),
  0::bigint,
  'authenticated clients cannot directly insert transaction items or payments'
);
select is(
  has_table_privilege('authenticated', 'public.profiles', 'UPDATE'),
  false,
  'authenticated clients cannot directly change profile roles or salon assignments'
);
select is(
  has_table_privilege('authenticated', 'public.profiles', 'INSERT'),
  false,
  'authenticated clients cannot directly create profile assignments'
);
select is(
  has_table_privilege('authenticated', 'public.payments', 'UPDATE'),
  false,
  'authenticated clients cannot rewrite payment history'
);
select is(
  (select count(*) from (values ('anon'), ('authenticated')) as caller(role_name)
   where has_function_privilege(
     role_name,
     'public.write_audit_event(uuid,uuid,text,uuid,text,jsonb,jsonb)',
     'EXECUTE'
   )
   or has_function_privilege(role_name, 'public.audit_operational_change()', 'EXECUTE')),
  0::bigint,
  'audit writer functions are not executable by API roles'
);
select throws_ok(
  $$update public.profiles set role = 'manager' where id = '00000000-0000-0000-0000-000000000001'$$,
  'P0001',
  'A salon must retain at least one owner.',
  'last owner cannot be demoted'
);
select throws_ok(
  $$update public.profiles set salon_id = '10000000-0000-0000-0000-000000000002' where id = '00000000-0000-0000-0000-000000000001'$$,
  'P0001',
  'A salon must retain at least one owner.',
  'last owner cannot be reassigned to another salon'
);
select throws_ok(
  $$delete from public.profiles where id = '00000000-0000-0000-0000-000000000001'$$,
  'P0001',
  'A salon must retain at least one owner.',
  'last owner profile cannot be deleted'
);
select throws_ok(
  $$delete from auth.users where id = '00000000-0000-0000-0000-000000000001'$$,
  'P0001',
  'A salon must retain at least one owner.',
  'Auth account deletion cannot cascade away the last owner'
);

select * from finish();

rollback;
