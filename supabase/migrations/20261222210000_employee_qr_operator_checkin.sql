begin;

-- Check-ins are created by the operator/admin, whose company can differ from
-- the employee's company (and global admins have no company of their own).
-- The trigger and insert policy below validate the employee/company pairing.
alter table public.trips
  drop constraint if exists trips_creator_company_fk;

alter table public.employees
  add column if not exists qr_token uuid not null default gen_random_uuid();

create unique index if not exists employees_qr_token_unique
  on public.employees(qr_token);

drop policy if exists trips_insert_employee_self on public.trips;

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

drop policy if exists trips_insert_operator_checkin on public.trips;

create policy trips_insert_operator_checkin
on public.trips for insert
to authenticated
with check (
  public.is_active_profile()
  and created_by = auth.uid()
  and employee_id is not null
  and (
    public.is_global_admin()
    or (
      (public.current_profile()).role in ('operator', 'admin')
      and company_id = (public.current_profile()).company_id
    )
  )
  and exists (
    select 1
    from public.employees e
    where e.id = employee_id
      and e.company_id = trips.company_id
      and e.is_active
  )
  and exists (
    select 1
    from public.company_routes cr
    join public.routes r on r.id = cr.route_id
    where cr.company_id = trips.company_id
      and cr.route_id = trips.route_id
      and cr.is_active
      and r.is_active
  )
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

  if actor.id is null or new.created_by is distinct from auth.uid() then
    raise exception 'El usuario no está activo o no puede registrar este traslado';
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

  if actor.role = 'employee' then
    if actor.company_id is distinct from new.company_id
      or actor.employee_id is distinct from new.employee_id then
      raise exception 'El empleado solo puede registrar su propio traslado';
    end if;

    if not public.can_request_transport(new.company_id, new.occurred_at) then
      raise exception 'La empresa no acepta traslados para esa fecha y hora';
    end if;
  elsif actor.role in ('operator', 'admin') then
    if actor.company_id is distinct from new.company_id then
      raise exception 'No puedes registrar traslados para otra empresa';
    end if;
    perform pg_advisory_xact_lock(
      pg_catalog.hashtext(new.employee_id::text),
      pg_catalog.hashtext(new.trip_type)
    );
    if exists (
      select 1
      from public.trips t
      where t.employee_id = new.employee_id
        and t.trip_type = new.trip_type
        and t.voided_at is null
        and t.occurred_at >= now() - interval '1 minute'
    ) then
      raise exception 'Este empleado ya tiene un check-in de ese tipo registrado hace menos de un minuto';
    end if;
  elsif actor.role = 'global_admin' then
    perform pg_advisory_xact_lock(
      pg_catalog.hashtext(new.employee_id::text),
      pg_catalog.hashtext(new.trip_type)
    );
    if exists (
      select 1
      from public.trips t
      where t.employee_id = new.employee_id
        and t.trip_type = new.trip_type
        and t.voided_at is null
        and t.occurred_at >= now() - interval '1 minute'
    ) then
      raise exception 'Este empleado ya tiene un check-in de ese tipo registrado hace menos de un minuto';
    end if;
  else
    raise exception 'Este perfil no puede registrar traslados';
  end if;

  if new.route_id is null then
    if actor.role <> 'employee'
      or coalesce(to_jsonb(new) ->> 'destination_label', '') = '' then
      raise exception 'Selecciona un destino para el traslado';
    end if;
  elsif not exists (
    select 1
    from public.company_routes cr
    join public.routes r on r.id = cr.route_id
    where cr.company_id = new.company_id
      and cr.route_id = new.route_id
      and cr.is_active
      and r.is_active
  ) then
    raise exception 'La ruta no está disponible para la empresa';
  end if;

  new.requested_at = now();
  return new;
end;
$$;

commit;
