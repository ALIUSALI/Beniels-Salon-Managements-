create or replace function public.has_active_salon_membership()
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
      and (
        (p.role in ('owner', 'admin') and p.employee_id is null)
        or (
          p.role in ('manager', 'employee')
          and p.employee_id is not null
          and exists (
            select 1
            from public.employees e
            where e.id = p.employee_id
              and e.salon_id = p.salon_id
              and e.employment_status = 'active'
          )
        )
      )
  )
$$;

revoke all on function public.has_active_salon_membership()
from public, anon, authenticated;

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
    and public.has_active_salon_membership()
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
    and public.has_active_salon_membership()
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
    and public.has_active_salon_membership()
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
      and public.has_active_salon_membership()
  )
$$;
