-- Preserve the existing migration files and apply these privilege corrections
-- forward. Keep audit writers callable only from trusted database code.
revoke all on function public.write_audit_event(uuid, uuid, text, uuid, text, jsonb, jsonb)
  from public, anon, authenticated;
revoke all on function public.audit_operational_change()
  from public, anon, authenticated;

create or replace function public.prevent_last_salon_owner_loss()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_lock_salon_id uuid;
  v_owner_count bigint;
begin
  if tg_op = 'UPDATE' then
    if old.role <> 'owner' and new.role <> 'owner' then
      return new;
    end if;

    if old.role = 'owner'
       and new.role = 'owner'
       and new.salon_id is not distinct from old.salon_id then
      return new;
    end if;

    for v_lock_salon_id in
      select distinct affected.salon_id
      from (values (old.salon_id), (new.salon_id)) as affected(salon_id)
      where affected.salon_id is not null
      order by affected.salon_id
    loop
      perform pg_advisory_xact_lock(
        hashtextextended('salon-owner:' || v_lock_salon_id::text, 0)
      );
    end loop;

    if old.role = 'owner' and old.salon_id is not null then
      select count(*) into v_owner_count
      from public.profiles p
      where p.salon_id = old.salon_id
        and p.role = 'owner';

      if v_owner_count <= 1 then
        raise exception 'A salon must retain at least one owner.';
      end if;
    end if;

    return new;
  end if;

  if old.role <> 'owner' or old.salon_id is null then
    return old;
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('salon-owner:' || old.salon_id::text, 0)
  );

  select count(*) into v_owner_count
  from public.profiles p
  where p.salon_id = old.salon_id
    and p.role = 'owner';

  if v_owner_count <= 1 then
    raise exception 'A salon must retain at least one owner.';
  end if;

  return old;
end;
$$;

revoke all on function public.prevent_last_salon_owner_loss()
  from public, anon, authenticated;

create trigger profiles_prevent_last_owner_loss
before delete or update of role, salon_id on public.profiles
for each row execute function public.prevent_last_salon_owner_loss();
