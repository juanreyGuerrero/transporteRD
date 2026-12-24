begin;

alter table public.trips
  alter column route_id drop not null,
  add column destination_label text,
  add constraint trips_destination_label_not_blank
    check (destination_label is null or btrim(destination_label) <> ''),
  add constraint trips_route_or_destination_required
    check (
      route_id is not null
      or (destination_label is not null and btrim(destination_label) <> '')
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

    if new.route_id is null and (
      new.destination_label is null
      or btrim(new.destination_label) = ''
    ) then
      raise exception 'Selecciona un destino para el traslado';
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

  if (new.route_id is null and actor.role <> 'employee')
    or (new.route_id is not null and not exists (
      select 1
      from public.company_routes cr
      join public.routes r on r.id = cr.route_id
      where cr.company_id = new.company_id
        and cr.route_id = new.route_id
        and cr.is_active
        and r.is_active
    )) then
    raise exception 'La ruta no está disponible para la empresa';
  end if;

  new.requested_at = now();
  return new;
end;
$$;

commit;
