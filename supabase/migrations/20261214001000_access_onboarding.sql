-- Replace the initial broad policies. PostgreSQL permissive policies are
-- OR-combined, so the old policies must be removed before the new ones apply.

create or replace function public.current_salon_id()
returns uuid
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
  select p.salon_id
  from public.profiles p
  where p.id = auth.uid()
$$;

create or replace function public.current_salon_role()
returns text
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
  select p.role
  from public.profiles p
  where p.id = auth.uid()
$$;

create or replace function public.current_employee_id()
returns uuid
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
  select p.employee_id
  from public.profiles p
  where p.id = auth.uid()
$$;

create or replace function public.has_salon_role(p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.salon_id is not null
      and p.role = any (p_roles)
  )
$$;

create or replace function public.can_view_transaction(p_transaction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
  select exists (
    select 1
    from public.service_transactions t
    where t.id = p_transaction_id
      and t.salon_id = public.current_salon_id()
      and (
        public.current_salon_role() = any (array['owner', 'admin', 'manager']::text[])
        or (
          public.current_salon_role() = 'employee'
          and t.employee_id = public.current_employee_id()
        )
      )
  )
$$;

create or replace function public.can_operate_transaction(p_transaction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
  select exists (
    select 1
    from public.service_transactions t
    where t.id = p_transaction_id
      and t.salon_id = public.current_salon_id()
      and (
        public.current_salon_role() = any (array['owner', 'admin', 'manager']::text[])
        or (
          public.current_salon_role() = 'employee'
          and t.employee_id = public.current_employee_id()
        )
      )
  )
$$;

create or replace function public.is_authorized()
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
  select public.has_salon_role(array['owner', 'admin', 'manager']::text[])
$$;

create or replace function public.register_salon(p_name text)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_user_id uuid := auth.uid();
  v_salon_id uuid;
  v_name text := btrim(p_name);
begin
  if v_user_id is null then
    raise exception 'authentication required';
  end if;
  if v_name is null or length(v_name) < 2 or length(v_name) > 120 then
    raise exception 'salon name must be between 2 and 120 characters';
  end if;
  if not exists (
    select 1 from auth.users u
    where u.id = v_user_id and u.email_confirmed_at is not null
  ) then
    raise exception 'verify your email before registering a salon';
  end if;

  perform 1
  from public.profiles p
  where p.id = v_user_id
  for update;
  if not found then
    raise exception 'profile not found';
  end if;
  if exists (
    select 1 from public.profiles p
    where p.id = v_user_id
      and (p.salon_id is not null or p.role <> 'employee')
  ) then
    raise exception 'this account is already assigned to a salon';
  end if;

  insert into public.salons(name) values (v_name)
  returning id into v_salon_id;

  update public.profiles
  set salon_id = v_salon_id, role = 'owner'
  where id = v_user_id;

  insert into public.audit_logs (
    salon_id, actor_id, entity_type, entity_id, action, after_data
  ) values (
    v_salon_id, v_user_id, 'salon', v_salon_id, 'registered',
    jsonb_build_object('name', v_name, 'owner_id', v_user_id)
  );

  return v_salon_id;
end;
$$;

create or replace function public.assign_salon_member(
  p_email text,
  p_employee_id uuid,
  p_role text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_actor_id uuid := auth.uid();
  v_salon_id uuid := public.current_salon_id();
  v_actor_role text := public.current_salon_role();
  v_target_id uuid;
begin
  if v_actor_role not in ('owner', 'admin') then
    raise exception 'owner or admin role required';
  end if;
  if p_role is null or p_role not in ('admin', 'manager', 'employee') then
    raise exception 'only owner registration can establish an owner';
  end if;
  if p_role = 'admin' and v_actor_role <> 'owner' then
    raise exception 'only an owner may assign an admin';
  end if;

  select u.id into v_target_id
  from auth.users u
  where lower(u.email) = lower(btrim(p_email))
    and u.email_confirmed_at is not null;
  if v_target_id is null then
    raise exception 'no verified account exists for that email';
  end if;
  if v_target_id = v_actor_id then
    raise exception 'you cannot assign a role to yourself';
  end if;

  if p_role = 'admin' then
    if p_employee_id is not null then
      raise exception 'admin membership must not be linked to an employee record';
    end if;
  elsif p_employee_id is null or not exists (
    select 1 from public.employees e
    where e.id = p_employee_id
      and e.salon_id = v_salon_id
      and e.employment_status = 'active'
  ) then
    raise exception 'an active employee in this salon is required';
  end if;

  perform 1
  from public.profiles p
  where p.id = v_target_id
  for update;
  if not found or exists (
    select 1 from public.profiles p
    where p.id = v_target_id
      and (p.salon_id is not null or p.employee_id is not null or p.role <> 'employee')
  ) then
    raise exception 'account is already assigned to a salon';
  end if;

  update public.profiles
  set salon_id = v_salon_id, employee_id = p_employee_id, role = p_role
  where id = v_target_id;

  insert into public.audit_logs (
    salon_id, actor_id, entity_type, entity_id, action, after_data
  ) values (
    v_salon_id, v_actor_id, 'profile', v_target_id, 'member_assigned',
    jsonb_build_object('role', p_role, 'employee_id', p_employee_id)
  );

  return v_target_id;
end;
$$;

create or replace function public.change_salon_member_role(
  p_user_id uuid,
  p_role text,
  p_employee_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_salon_id uuid := public.current_salon_id();
  v_actor_role text := public.current_salon_role();
  v_target_role text;
  v_target_employee_id uuid;
begin
  if v_actor_role not in ('owner', 'admin') then
    raise exception 'owner or admin role required';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'self role changes are not allowed';
  end if;
  if p_role is null or p_role not in ('owner', 'admin', 'manager', 'employee') then
    raise exception 'invalid salon role';
  end if;
  if v_actor_role <> 'owner' and p_role in ('owner', 'admin') then
    raise exception 'only an owner may assign owner or admin roles';
  end if;

  select p.role into v_target_role
  from public.profiles p
  where p.id = p_user_id and p.salon_id = v_salon_id
  for update;
  if not found then
    raise exception 'member not found in this salon';
  end if;
  if v_target_role = 'owner' and v_actor_role <> 'owner' then
    raise exception 'only an owner may change another owner role';
  end if;
  if p_role in ('manager', 'employee') then
    if p_employee_id is null or not exists (
      select 1 from public.employees e
      where e.id = p_employee_id
        and e.salon_id = v_salon_id
        and e.employment_status = 'active'
    ) then
      raise exception 'manager and employee roles require an active employee in this salon';
    end if;
    if exists (
      select 1 from public.profiles p
      where p.employee_id = p_employee_id
        and p.id <> p_user_id
    ) then
      raise exception 'employee record is already linked to another account';
    end if;
  elsif p_employee_id is not null then
    raise exception 'owner and admin roles cannot be linked to an employee record';
  end if;

  select p.employee_id into v_target_employee_id
  from public.profiles p
  where p.id = p_user_id;

  update public.profiles
  set role = p_role,
      employee_id = p_employee_id
  where id = p_user_id and salon_id = v_salon_id;

  insert into public.audit_logs (
    salon_id, actor_id, entity_type, entity_id, action, before_data, after_data
  ) values (
    v_salon_id, auth.uid(), 'profile', p_user_id, 'role_changed',
    jsonb_build_object('role', v_target_role, 'employee_id', v_target_employee_id),
    jsonb_build_object('role', p_role, 'employee_id', p_employee_id)
  );
end;
$$;

-- A salon owner can only be changed through the explicit owner-controlled
-- membership RPCs. The Auth trigger always creates an unassigned employee.
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
begin
  insert into public.profiles (id, full_name, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', new.email),
    'employee'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

-- Remove every permissive initial policy before installing the role matrix.
drop policy "profiles self read" on public.profiles;
drop policy "salon read" on public.salons;
drop policy "employees tenant read" on public.employees;
drop policy "employees authorized write" on public.employees;
drop policy "services tenant read" on public.services;
drop policy "services authorized write" on public.services;
drop policy "attendance tenant read" on public.attendance;
drop policy "attendance authorized write" on public.attendance;
drop policy "transactions tenant read" on public.service_transactions;
drop policy "transactions authorized write" on public.service_transactions;
drop policy "items tenant read" on public.transaction_items;
drop policy "payments tenant read" on public.payments;
drop policy "payments authorized write" on public.payments;
drop policy "commission authorized" on public.commission_settings;
drop policy "customers tenant" on public.customers;
drop policy "audit authorized" on public.audit_logs;

create policy "salon members read salon"
on public.salons for select
using (id = public.current_salon_id());

create policy "owners and admins update salon"
on public.salons for update
using (id = public.current_salon_id() and public.has_salon_role(array['owner', 'admin']))
with check (id = public.current_salon_id() and public.has_salon_role(array['owner', 'admin']));

create policy "users read own profile and salon admins read members"
on public.profiles for select
using (
  id = auth.uid()
  or (
    salon_id = public.current_salon_id()
    and public.has_salon_role(array['owner', 'admin'])
  )
);

create policy "salon operators read employees"
on public.employees for select
using (
  salon_id = public.current_salon_id()
  and (
    public.has_salon_role(array['owner', 'admin', 'manager'])
    or id = public.current_employee_id()
  )
);

create policy "owners and admins create employees"
on public.employees for insert
with check (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin'])
);

create policy "owners and admins update employees"
on public.employees for update
using (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin'])
)
with check (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin'])
);

create policy "salon members read services"
on public.services for select
using (salon_id = public.current_salon_id());

create policy "owners and admins create services"
on public.services for insert
with check (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin'])
);

create policy "owners and admins update services"
on public.services for update
using (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin'])
)
with check (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin'])
);

create policy "salon members read attendance"
on public.attendance for select
using (
  salon_id = public.current_salon_id()
  and (
    public.has_salon_role(array['owner', 'admin', 'manager'])
    or employee_id = public.current_employee_id()
  )
);

create policy "operators record attendance"
on public.attendance for insert
with check (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin', 'manager'])
);

create policy "operators correct attendance"
on public.attendance for update
using (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin', 'manager'])
)
with check (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin', 'manager'])
);

create policy "authorized users read commissions"
on public.commission_settings for select
using (
  salon_id = public.current_salon_id()
  and (
    public.has_salon_role(array['owner', 'admin', 'manager'])
    or employee_id = public.current_employee_id()
  )
);

create policy "authorized users read customers"
on public.customers for select
using (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin', 'manager'])
);

create policy "operators create customers"
on public.customers for insert
with check (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin', 'manager'])
);

create policy "operators update customers"
on public.customers for update
using (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin', 'manager'])
)
with check (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin', 'manager'])
);

create policy "members read permitted transactions"
on public.service_transactions for select
using (public.can_view_transaction(id));

create policy "members read permitted transaction items"
on public.transaction_items for select
using (public.can_view_transaction(transaction_id));

create policy "authorized same-salon transaction item insert"
on public.transaction_items for insert
with check (
  salon_id = public.current_salon_id()
  and public.can_operate_transaction(transaction_id)
  and exists (
    select 1
    from public.service_transactions t
    where t.id = transaction_id
      and t.salon_id = transaction_items.salon_id
  )
);

create policy "members read permitted payments"
on public.payments for select
using (public.can_view_transaction(transaction_id));

create policy "members read permitted commission reversals"
on public.commission_reversals for select
using (public.can_view_transaction(transaction_id));

create policy "owners and admins read audit history"
on public.audit_logs for select
using (
  salon_id = public.current_salon_id()
  and public.has_salon_role(array['owner', 'admin'])
);

-- Revoke broad default API privileges, then grant only the read and operational
-- writes represented by the policies above. Financial writes go through RPCs.
revoke all on public.salons,
  public.profiles,
  public.employees,
  public.commission_settings,
  public.attendance,
  public.services,
  public.customers,
  public.service_transactions,
  public.transaction_items,
  public.payments,
  public.commission_reversals,
  public.audit_logs
from anon, authenticated;

grant select on public.salons,
  public.profiles,
  public.employees,
  public.commission_settings,
  public.attendance,
  public.services,
  public.customers,
  public.service_transactions,
  public.transaction_items,
  public.payments,
  public.commission_reversals,
  public.audit_logs
to authenticated;

grant insert, update on public.employees, public.services, public.attendance, public.customers
to authenticated;

revoke all on function public.current_salon_id() from public, anon;
revoke all on function public.current_salon_role() from public, anon;
revoke all on function public.current_employee_id() from public, anon;
revoke all on function public.has_salon_role(text[]) from public, anon;
revoke all on function public.can_view_transaction(uuid) from public, anon;
revoke all on function public.can_operate_transaction(uuid) from public, anon;
revoke all on function public.is_authorized() from public, anon;
revoke all on function public.record_payment(uuid, numeric, text, text, text) from public, anon, authenticated;
revoke all on function public.register_salon(text) from public, anon;
revoke all on function public.assign_salon_member(text, uuid, text) from public, anon;
revoke all on function public.change_salon_member_role(uuid, text, uuid) from public, anon;

grant execute on function public.current_salon_id() to authenticated;
grant execute on function public.current_salon_role() to authenticated;
grant execute on function public.current_employee_id() to authenticated;
grant execute on function public.has_salon_role(text[]) to authenticated;
grant execute on function public.can_view_transaction(uuid) to authenticated;
grant execute on function public.can_operate_transaction(uuid) to authenticated;
grant execute on function public.is_authorized() to authenticated;
grant execute on function public.register_salon(text) to authenticated;
grant execute on function public.assign_salon_member(text, uuid, text) to authenticated;
grant execute on function public.change_salon_member_role(uuid, text, uuid) to authenticated;
