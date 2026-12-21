begin;

alter table public.transport_requests
  alter column travel_date type timestamptz
  using (travel_date::timestamp at time zone 'America/La_Paz');

alter table public.transport_requests
  rename column travel_date to trip_at;

alter table public.transport_requests
  add column trip_type text not null,
  add column shift text not null,
  add column is_active boolean not null default true,
  drop constraint transport_requests_status,
  drop column status;

alter table public.transport_requests
  add constraint transport_requests_trip_type
    check (trip_type in ('Entrada', 'Salida')),
  add constraint transport_requests_shift_not_blank
    check (btrim(shift) <> '');

alter index public.transport_requests_company_travel_idx
  rename to transport_requests_company_trip_at_idx;

create index transport_requests_employee_trip_at_idx
  on public.transport_requests(employee_id, trip_at desc);

create index transport_requests_company_trip_type_idx
  on public.transport_requests(company_id, trip_type, trip_at desc);

create or replace function public.can_request_transport(
  p_company_id uuid,
  p_trip_at timestamptz
)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  cutoff time;
  trip_date date;
  today_local date;
  current_time_local time;
begin
  select c.request_cutoff_time
  into cutoff
  from public.companies c
  where c.id = p_company_id
    and c.is_active;

  if cutoff is null then
    return false;
  end if;

  trip_date := (p_trip_at at time zone 'America/La_Paz')::date;
  today_local := (now() at time zone 'America/La_Paz')::date;
  current_time_local := (now() at time zone 'America/La_Paz')::time;

  return (
    trip_date > today_local
    or (trip_date = today_local and current_time_local <= cutoff)
  );
end;
$$;

revoke all on function public.can_request_transport(uuid, timestamptz)
  from public, anon, authenticated;

create or replace function public.validate_transport_request()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.can_request_transport(new.company_id, new.trip_at) then
    raise exception 'La solicitud excede la hora limite o la empresa no acepta traslados';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = new.profile_id
      and p.id = auth.uid()
      and p.company_id = new.company_id
      and p.is_active
      and p.role in ('operator', 'admin')
  ) then
    raise exception 'El usuario no esta activo o no pertenece a la empresa';
  end if;

  if new.employee_id is not null and not exists (
    select 1
    from public.employees e
    where e.id = new.employee_id
      and e.company_id = new.company_id
      and e.is_active
  ) then
    raise exception 'El empleado no esta activo o no pertenece a la empresa';
  end if;

  if not exists (
    select 1
    from public.company_routes cr
    join public.routes r on r.id = cr.route_id
    where cr.company_id = new.company_id
      and cr.route_id = new.route_id
      and cr.is_active
      and r.is_active
  ) then
    raise exception 'La ruta no esta disponible para la empresa';
  end if;

  new.requested_at = now();
  return new;
end;
$$;

drop function public.can_request_transport(uuid, date);

commit;
