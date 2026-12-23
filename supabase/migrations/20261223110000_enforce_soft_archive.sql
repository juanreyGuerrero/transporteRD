-- Soft archive is a one-way service operation. Clients can still deactivate
-- active records, and archived rows stay readable so trip history keeps names.

create or replace function public.reject_archived_mutation()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if new.archived_at is not null
      and coalesce(current_setting('app.archiving', true), '') <> '1' then
      raise exception 'Archived records cannot be created directly'
        using errcode = '42501';
    end if;
  elsif old.archived_at is not null then
    raise exception 'Archived records cannot be modified'
      using errcode = '42501';
  elsif new.archived_at is distinct from old.archived_at
    and coalesce(current_setting('app.archiving', true), '') <> '1' then
    raise exception 'Only the admin service can archive records'
      using errcode = '42501';
  end if;

  if new.archived_at is not null and new.is_active then
    raise exception 'Archived records must stay inactive'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

drop trigger if exists companies_reject_archived_mutation on public.companies;
create trigger companies_reject_archived_mutation
before insert or update on public.companies
for each row execute function public.reject_archived_mutation();

drop trigger if exists employees_reject_archived_mutation on public.employees;
create trigger employees_reject_archived_mutation
before insert or update on public.employees
for each row execute function public.reject_archived_mutation();

drop trigger if exists profiles_reject_archived_mutation on public.profiles;
create trigger profiles_reject_archived_mutation
before insert or update on public.profiles
for each row execute function public.reject_archived_mutation();

create or replace function public.archive_admin_record(p_kind text, p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role public.app_role;
  v_employee_id uuid;
begin
  perform set_config('app.archiving', '1', true);

  if p_kind = 'company' then
    update public.companies
      set is_active = false, archived_at = now()
      where id = p_id and archived_at is null;
    if not found then
      raise exception 'Record not found or already archived'
        using errcode = 'P0002';
    end if;

    update public.employees
      set is_active = false, archived_at = now()
      where company_id = p_id and archived_at is null;

    update public.profiles
      set is_active = false, archived_at = now()
      where company_id = p_id
        and role in ('operator', 'admin', 'employee')
        and archived_at is null;
    return;
  end if;

  if p_kind = 'passenger' then
    update public.employees
      set is_active = false, archived_at = now()
      where id = p_id and archived_at is null;
    if not found then
      raise exception 'Record not found or already archived'
        using errcode = 'P0002';
    end if;

    update public.profiles
      set is_active = false, archived_at = now()
      where employee_id = p_id and archived_at is null;
    return;
  end if;

  if p_kind = 'user' then
    select role, employee_id
      into v_role, v_employee_id
      from public.profiles
      where id = p_id and archived_at is null;
    if not found then
      raise exception 'Record not found or already archived'
        using errcode = 'P0002';
    end if;
    if v_role = 'global_admin' then
      raise exception 'Global administrators cannot be archived here'
        using errcode = '42501';
    end if;

    update public.profiles
      set is_active = false, archived_at = now()
      where id = p_id and archived_at is null;

    if v_employee_id is not null then
      update public.employees
        set is_active = false, archived_at = now()
        where id = v_employee_id and archived_at is null;
      update public.profiles
        set is_active = false, archived_at = now()
        where employee_id = v_employee_id and archived_at is null;
    end if;
    return;
  end if;

  raise exception 'Invalid archive request' using errcode = '22023';
end;
$$;

create or replace function public.list_admin_directory(p_company_id uuid)
returns setof jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', users.id,
    'email', users.email,
    'profile', case
      when profiles.id is null then null
      else jsonb_build_object(
        'id', profiles.id,
        'company_id', profiles.company_id,
        'employee_id', profiles.employee_id,
        'role', profiles.role,
        'full_name', profiles.full_name,
        'is_active', profiles.is_active,
        'archived_at', profiles.archived_at
      )
    end
  )
  from auth.users as users
  left join public.profiles as profiles on profiles.id = users.id
  where profiles.archived_at is null
    and (p_company_id is null or profiles.company_id = p_company_id)
  order by users.email;
$$;

revoke all on function public.reject_archived_mutation()
  from public, anon, authenticated;
revoke all on function public.archive_admin_record(text, uuid)
  from public, anon, authenticated;
revoke all on function public.list_admin_directory(uuid)
  from public, anon, authenticated;
grant execute on function public.archive_admin_record(text, uuid) to service_role;
grant execute on function public.list_admin_directory(uuid) to service_role;
