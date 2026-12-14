create extension if not exists pgcrypto;

create table if not exists public.salons (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  currency text not null default 'KES' check (currency='KES'),
  timezone text not null default 'Africa/Nairobi',
  created_at timestamptz not null default now()
);

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  salon_id uuid references public.salons(id),
  full_name text,
  role text not null default 'employee' check (role in ('admin','manager','employee')),
  created_at timestamptz not null default now()
);

create table if not exists public.employees (
  id uuid primary key default gen_random_uuid(),
  salon_id uuid not null references public.salons(id) on delete cascade,
  full_name text not null,
  phone text,email text,position text,
  employment_status text not null default 'active' check (employment_status in ('active','inactive')),
  notes text,date_joined date not null default current_date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.commission_settings (
  id uuid primary key default gen_random_uuid(),
  salon_id uuid not null references public.salons(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete cascade,
  type text not null check (type in ('percentage','fixed')),
  basis text not null default 'amount_charged' check (basis='amount_charged'),
  percentage_basis_points integer check (percentage_basis_points between 0 and 10000),
  fixed_amount numeric(12,2) check (fixed_amount>=0),
  effective_from date not null default current_date,
  effective_to date,
  created_at timestamptz not null default now()
);

create table if not exists public.attendance (
  id uuid primary key default gen_random_uuid(),
  salon_id uuid not null references public.salons(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete restrict,
  attendance_date date not null,
  status text not null check (status in ('present','absent','late','half_day','approved_leave','off_day')),
  check_in_time time,notes text,created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  unique(employee_id,attendance_date)
);

create table if not exists public.services (
  id uuid primary key default gen_random_uuid(),
  salon_id uuid not null references public.salons(id) on delete cascade,
  name text not null,
  description text,
  catalogue_price numeric(12,2),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique(salon_id,name)
);

create table if not exists public.customers (
  id uuid primary key default gen_random_uuid(),
  salon_id uuid not null references public.salons(id) on delete cascade,
  full_name text,phone text,email text,notes text,
  created_at timestamptz not null default now()
);

create table if not exists public.service_transactions (
  id uuid primary key default gen_random_uuid(),
  salon_id uuid not null references public.salons(id) on delete cascade,
  transaction_reference text not null,
  transaction_date timestamptz not null default now(),
  customer_id uuid references public.customers(id),
  employee_id uuid not null references public.employees(id) on delete restrict,
  amount_charged numeric(12,2) not null check(amount_charged>=0),
  discount numeric(12,2) not null default 0 check(discount>=0),
  amount_paid numeric(12,2) not null default 0 check(amount_paid>=0),
  outstanding_balance numeric(12,2) not null default 0 check(outstanding_balance>=0),
  payment_status text not null default 'unpaid' check(payment_status in ('unpaid','partially_paid','paid')),
  commission_rate_basis_points integer,
  commission_amount numeric(12,2) not null default 0,
  salon_share numeric(12,2) not null default 0,
  reversal_reason text,reversed_at timestamptz,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(salon_id,transaction_reference)
);

create table if not exists public.transaction_items (
  id uuid primary key default gen_random_uuid(),
  transaction_id uuid not null references public.service_transactions(id) on delete cascade,
  service_id uuid references public.services(id) on delete restrict,
  service_name text not null,
  catalogue_price numeric(12,2),
  original_price numeric(12,2) not null,
  discount numeric(12,2) not null default 0,
  amount_charged numeric(12,2) not null
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  salon_id uuid not null references public.salons(id) on delete cascade,
  transaction_id uuid not null references public.service_transactions(id) on delete restrict,
  payment_reference text not null,
  amount numeric(12,2) not null check(amount>0),
  payment_method text not null,
  payment_date timestamptz not null default now(),
  notes text,created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  unique(salon_id,payment_reference)
);

create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  salon_id uuid not null references public.salons(id) on delete cascade,
  actor_id uuid references auth.users(id),
  entity_type text not null,
  entity_id uuid,
  action text not null,
  before_data jsonb,
  after_data jsonb,
  created_at timestamptz not null default now()
);

create index employees_salon_status_idx on public.employees(salon_id,employment_status);
create index attendance_salon_date_idx on public.attendance(salon_id,attendance_date);
create index services_salon_active_idx on public.services(salon_id,is_active);
create index transactions_salon_date_idx on public.service_transactions(salon_id,transaction_date);
create index payments_salon_date_idx on public.payments(salon_id,payment_date);

create or replace function public.current_salon_id() returns uuid
language sql stable security definer set search_path=public as $$
  select salon_id from public.profiles where id=auth.uid()
$$;

create or replace function public.is_authorized() returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.profiles where id=auth.uid() and role in ('admin','manager'))
$$;

alter table public.salons enable row level security;
alter table public.profiles enable row level security;
alter table public.employees enable row level security;
alter table public.commission_settings enable row level security;
alter table public.attendance enable row level security;
alter table public.services enable row level security;
alter table public.customers enable row level security;
alter table public.service_transactions enable row level security;
alter table public.transaction_items enable row level security;
alter table public.payments enable row level security;
alter table public.audit_logs enable row level security;

create policy "profiles self read" on public.profiles for select using (id=auth.uid());
create policy "salon read" on public.salons for select using (id=public.current_salon_id());
create policy "employees tenant read" on public.employees for select using (salon_id=public.current_salon_id());
create policy "employees authorized write" on public.employees for all using (salon_id=public.current_salon_id() and public.is_authorized()) with check(salon_id=public.current_salon_id() and public.is_authorized());
create policy "services tenant read" on public.services for select using (salon_id=public.current_salon_id());
create policy "services authorized write" on public.services for all using (salon_id=public.current_salon_id() and public.is_authorized()) with check(salon_id=public.current_salon_id() and public.is_authorized());
create policy "attendance tenant read" on public.attendance for select using (salon_id=public.current_salon_id());
create policy "attendance authorized write" on public.attendance for all using (salon_id=public.current_salon_id() and public.is_authorized()) with check(salon_id=public.current_salon_id() and public.is_authorized());
create policy "transactions tenant read" on public.service_transactions for select using (salon_id=public.current_salon_id());
create policy "transactions authorized write" on public.service_transactions for all using (salon_id=public.current_salon_id() and public.is_authorized()) with check(salon_id=public.current_salon_id() and public.is_authorized());
create policy "items tenant read" on public.transaction_items for select using (exists(select 1 from public.service_transactions t where t.id=transaction_id and t.salon_id=public.current_salon_id()));
create policy "payments tenant read" on public.payments for select using (salon_id=public.current_salon_id());
create policy "payments authorized write" on public.payments for all using (salon_id=public.current_salon_id() and public.is_authorized()) with check(salon_id=public.current_salon_id() and public.is_authorized());
create policy "commission authorized" on public.commission_settings for all using (salon_id=public.current_salon_id() and public.is_authorized()) with check(salon_id=public.current_salon_id() and public.is_authorized());
create policy "customers tenant" on public.customers for all using (salon_id=public.current_salon_id()) with check(salon_id=public.current_salon_id());
create policy "audit authorized" on public.audit_logs for select using (salon_id=public.current_salon_id() and public.is_authorized());

create or replace function public.handle_new_auth_user() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  insert into public.profiles(id,full_name,role)
  values (new.id,coalesce(new.raw_user_meta_data->>'full_name',new.email),'employee')
  on conflict(id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_auth_user();

create or replace function public.record_payment(p_transaction_id uuid,p_amount numeric,p_payment_method text,p_payment_reference text,p_notes text default null)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_salon_id uuid; v_paid numeric; v_outstanding numeric; v_payment_id uuid;
begin
  if not public.is_authorized() then raise exception 'insufficient permission'; end if;
  select salon_id,amount_paid,outstanding_balance into v_salon_id,v_paid,v_outstanding
  from public.service_transactions
  where id=p_transaction_id and salon_id=public.current_salon_id()
  for update;
  if v_salon_id is null then raise exception 'transaction not found'; end if;
  if p_amount<=0 then raise exception 'payment amount must be positive'; end if;
  if p_amount>v_outstanding then raise exception 'payment exceeds outstanding balance'; end if;
  insert into public.payments(salon_id,transaction_id,payment_reference,amount,payment_method,notes,created_by)
  values(v_salon_id,p_transaction_id,p_payment_reference,p_amount,p_payment_method,p_notes,auth.uid())
  returning id into v_payment_id;
  update public.service_transactions set
    amount_paid=v_paid+p_amount,
    outstanding_balance=greatest(0,v_outstanding-p_amount),
    payment_status=case when v_outstanding-p_amount<=0 then 'paid' else 'partially_paid' end,
    updated_at=now()
  where id=p_transaction_id;
  return v_payment_id;
end;
$$;
