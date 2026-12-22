begin;

alter table public.profiles
  add column employee_id uuid;

alter table public.profiles
  drop constraint if exists profile_role_company_scope;

alter table public.profiles
  add constraint profiles_company_employee_fk
  foreign key (company_id, employee_id)
  references public.employees(company_id, id)
  on delete restrict;

alter table public.profiles
  add constraint profiles_company_user_unique
  unique (company_id, id);

create unique index profiles_employee_id_unique
  on public.profiles(employee_id)
  where employee_id is not null;

alter table public.profiles
  add constraint profile_role_company_scope
  check (
    (role = 'global_admin' and company_id is null and employee_id is null)
    or (
      role in ('operator', 'admin')
      and company_id is not null
      and employee_id is null
    )
    or (
      role = 'employee'
      and company_id is not null
      and employee_id is not null
    )
  );

alter table public.employees
  drop constraint if exists employees_company_id_employee_number_key;

create unique index employees_active_number_unique
  on public.employees(company_id, employee_number)
  where is_active;

create index employees_company_active_name_idx
  on public.employees(company_id, full_name)
  where is_active;

create index routes_active_name_idx
  on public.routes(name)
  where is_active;

create index profiles_company_role_active_idx
  on public.profiles(company_id, role, is_active);

create or replace function public.is_active_profile()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.is_active
      and (
        p.role = 'global_admin'
        or exists (
          select 1
          from public.companies c
          where c.id = p.company_id
            and c.is_active
        )
      )
      and (
        p.role <> 'employee'
        or exists (
          select 1
          from public.employees e
          where e.id = p.employee_id
            and e.company_id = p.company_id
            and e.is_active
        )
      )
  );
$$;

create or replace function public.validate_employee_profile_link()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.role = 'employee' and not exists (
    select 1
    from public.employees e
    where e.id = new.employee_id
      and e.company_id = new.company_id
      and e.is_active
  ) then
    raise exception 'El perfil debe vincularse a un empleado activo de la empresa';
  end if;

  return new;
end;
$$;

create trigger validate_employee_profile_link_before_write
before insert or update of role, employee_id, company_id
on public.profiles
for each row execute function public.validate_employee_profile_link();

alter table public.transport_requests
  rename to trips;

alter table public.trips
  rename column profile_id to created_by;

alter table public.trips
  rename column trip_at to occurred_at;

alter table public.trips
  add constraint trips_creator_company_fk
  foreign key (company_id, created_by)
  references public.profiles(company_id, id)
  on delete restrict;

alter table public.trips
  alter column shift drop not null,
  add column voided_at timestamptz,
  add column voided_by uuid references public.profiles(id) on delete restrict,
  add column void_reason text;

alter table public.trips
  drop constraint if exists transport_requests_shift_not_blank,
  add constraint trips_void_fields_consistent check (
    (voided_at is null and voided_by is null and void_reason is null)
    or (
      voided_at is not null
      and voided_by is not null
      and void_reason is not null
      and btrim(void_reason) <> ''
    )
  );

alter trigger transport_requests_set_updated_at on public.trips
  rename to trips_set_updated_at;

drop trigger if exists validate_transport_request_before_write
  on public.trips;
drop function if exists public.validate_transport_request();

alter index public.transport_requests_profile_requested_idx
  rename to trips_created_by_requested_idx;
alter index public.transport_requests_company_trip_at_idx
  rename to trips_company_occurred_at_idx;
alter index public.transport_requests_employee_trip_at_idx
  rename to trips_employee_occurred_at_idx;
alter index public.transport_requests_company_trip_type_idx
  rename to trips_company_type_occurred_at_idx;
alter index public.transport_requests_route_idx
  rename to trips_route_idx;

create index trips_company_route_occurred_at_idx
  on public.trips(company_id, route_id, occurred_at desc);
create index trips_company_created_by_occurred_at_idx
  on public.trips(company_id, created_by, occurred_at desc);

drop policy if exists routes_select on public.routes;
drop policy if exists routes_global_admin_write on public.routes;

create policy routes_select_active_profiles
on public.routes for select
to authenticated
using (public.is_active_profile());

create policy routes_admin_insert
on public.routes for insert
to authenticated
with check (
  public.is_global_admin()
  or exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.role = 'admin'
      and p.is_active
      and public.is_active_profile()
  )
);

create policy routes_admin_update
on public.routes for update
to authenticated
using (
  public.is_global_admin()
  or exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.role = 'admin'
      and p.is_active
      and public.is_active_profile()
  )
)
with check (
  public.is_global_admin()
  or exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.role = 'admin'
      and p.is_active
      and public.is_active_profile()
  )
);

drop policy if exists employees_select on public.employees;
drop policy if exists employees_admin_write on public.employees;

create policy employees_select
on public.employees for select
to authenticated
using (
  public.is_global_admin()
  or (
    public.is_active_profile()
    and (
      public.is_company_admin(company_id)
      or (
        (public.current_profile()).role = 'operator'
        and (public.current_profile()).company_id = company_id
      )
      or (
        (public.current_profile()).role = 'employee'
        and (public.current_profile()).employee_id = id
      )
    )
  )
);

create policy employees_admin_insert
on public.employees for insert
to authenticated
with check (
  public.is_global_admin()
  or (
    public.is_active_profile()
    and public.is_company_admin(company_id)
  )
);

create policy employees_admin_update
on public.employees for update
to authenticated
using (
  public.is_global_admin()
  or (
    public.is_active_profile()
    and public.is_company_admin(company_id)
  )
)
with check (
  public.is_global_admin()
  or (
    public.is_active_profile()
    and public.is_company_admin(company_id)
  )
);

drop policy if exists profiles_update_own on public.profiles;
drop policy if exists profiles_admin_update on public.profiles;
drop policy if exists profiles_select on public.profiles;

create policy profiles_select
on public.profiles for select
to authenticated
using (
  id = auth.uid()
  or public.is_global_admin()
  or (
    company_id is not null
    and public.is_company_admin(company_id)
  )
  or (
    public.is_active_profile()
    and company_id = (public.current_profile()).company_id
    and (public.current_profile()).role in ('operator', 'admin')
  )
);

create policy profiles_update_own
on public.profiles for update
to authenticated
using (id = auth.uid() and is_active)
with check (
  id = auth.uid()
  and role = (public.current_profile()).role
  and company_id = (public.current_profile()).company_id
  and employee_id = (public.current_profile()).employee_id
  and is_active = (public.current_profile()).is_active
);

create policy profiles_admin_update
on public.profiles for update
to authenticated
using (
  id <> auth.uid()
  and company_id is not null
  and public.is_active_profile()
  and public.is_company_admin(company_id)
)
with check (
  id <> auth.uid()
  and company_id is not null
  and public.is_active_profile()
  and public.is_company_admin(company_id)
  and role in ('employee', 'operator', 'admin')
);

drop policy if exists transport_requests_select on public.trips;
drop policy if exists transport_requests_insert on public.trips;
drop policy if exists transport_requests_admin_update on public.trips;

create policy trips_select
on public.trips for select
to authenticated
using (
  public.is_active_profile()
  and company_id = (public.current_profile()).company_id
  and (
    (public.current_profile()).role in ('operator', 'admin')
    or (
      (public.current_profile()).role = 'employee'
      and created_by = auth.uid()
      and employee_id = (public.current_profile()).employee_id
    )
  )
);

create policy trips_insert_employee_self
on public.trips for insert
to authenticated
with check (
  public.is_active_profile()
  and (public.current_profile()).role = 'employee'
  and company_id = (public.current_profile()).company_id
  and employee_id = (public.current_profile()).employee_id
  and created_by = auth.uid()
);

create or replace function public.validate_trip()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  actor public.profiles;
begin
  select p.*
  into actor
  from public.profiles p
  where p.id = auth.uid()
    and p.is_active;

  if actor.id is null
    or actor.role <> 'employee'
    or actor.company_id is distinct from new.company_id
    or actor.employee_id is distinct from new.employee_id
    or new.created_by is distinct from auth.uid()
  then
    raise exception 'El empleado solo puede registrar su propio traslado';
  end if;

  if new.employee_id is null or not exists (
    select 1
    from public.employees e
    where e.id = new.employee_id
      and e.company_id = new.company_id
      and e.is_active
  ) then
    raise exception 'El empleado no está activo o no pertenece a la empresa';
  end if;

  if not exists (
    select 1
    from public.routes r
    where r.id = new.route_id
      and r.is_active
  ) then
    raise exception 'La ruta no está activa';
  end if;

  if not public.can_request_transport(new.company_id, new.occurred_at) then
    raise exception 'La empresa no acepta traslados para esa fecha y hora';
  end if;

  new.requested_at = now();
  return new;
end;
$$;

create trigger validate_trip_before_insert
before insert on public.trips
for each row execute function public.validate_trip();

create or replace function public.void_trip(
  p_trip_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor public.profiles;
  target public.trips;
begin
  select p.*
  into actor
  from public.profiles p
  where p.id = auth.uid()
    and p.is_active;

  if actor.id is null
    or actor.role not in ('operator', 'admin')
    or not public.is_active_profile()
  then
    raise exception using
      errcode = '42501',
      message = 'Solo operador o administrador activo puede anular traslados';
  end if;

  if p_reason is null or pg_catalog.btrim(p_reason) = '' then
    raise exception using
      errcode = '22023',
      message = 'El motivo de anulación es obligatorio';
  end if;

  select t.*
  into target
  from public.trips t
  where t.id = p_trip_id
  for update;

  if target.id is null then
    raise exception using
      errcode = 'P0002',
      message = 'No se encontró el traslado';
  end if;

  if target.company_id is distinct from actor.company_id then
    raise exception using
      errcode = '42501',
      message = 'No puedes anular traslados de otra empresa';
  end if;

  if target.voided_at is not null then
    raise exception using
      errcode = '22023',
      message = 'El traslado ya está anulado';
  end if;

  update public.trips
  set voided_at = pg_catalog.now(),
      voided_by = auth.uid(),
      void_reason = pg_catalog.btrim(p_reason)
  where id = p_trip_id;
end;
$$;

revoke all on function public.void_trip(uuid, text)
  from public, anon;
grant execute on function public.void_trip(uuid, text)
  to authenticated;

revoke update, delete on public.trips from anon, authenticated;
grant select, insert on public.trips to authenticated;

commit;
