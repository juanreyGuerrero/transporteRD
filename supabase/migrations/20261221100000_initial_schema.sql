create extension if not exists pgcrypto;

create type public.app_role as enum ('operator', 'admin', 'global_admin');

create table public.companies (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  request_cutoff_time time not null default time '18:00',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint companies_name_not_blank check (btrim(name) <> '')
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  company_id uuid references public.companies(id),
  role public.app_role not null default 'operator',
  full_name text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profile_role_company_scope check (
    (role = 'global_admin' and company_id is null)
    or (role in ('operator', 'admin') and company_id is not null)
  )
);

create table public.employees (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id),
  employee_number text not null,
  full_name text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, employee_number),
  unique (company_id, id),
  constraint employees_number_not_blank check (btrim(employee_number) <> ''),
  constraint employees_name_not_blank check (btrim(full_name) <> '')
);

create table public.routes (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  origin text not null,
  destination text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint routes_name_not_blank check (btrim(name) <> ''),
  constraint routes_origin_not_blank check (btrim(origin) <> ''),
  constraint routes_destination_not_blank check (btrim(destination) <> '')
);

create table public.company_routes (
  company_id uuid not null references public.companies(id) on delete cascade,
  route_id uuid not null references public.routes(id) on delete cascade,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (company_id, route_id)
);

create table public.transport_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id),
  employee_id uuid,
  profile_id uuid not null references public.profiles(id),
  route_id uuid not null references public.routes(id),
  travel_date date not null,
  requested_at timestamptz not null default now(),
  status text not null default 'pending',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint transport_requests_status check (
    status in ('pending', 'approved', 'in_progress', 'completed', 'cancelled')
  ),
  constraint employee_belongs_to_request_company
    foreign key (company_id, employee_id)
    references public.employees(company_id, id)
);

create index transport_requests_profile_requested_idx
  on public.transport_requests(profile_id, requested_at desc);

create index transport_requests_company_travel_idx
  on public.transport_requests(company_id, travel_date);

create index transport_requests_route_idx
  on public.transport_requests(route_id);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger companies_set_updated_at
before update on public.companies
for each row execute function public.set_updated_at();

create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

create trigger employees_set_updated_at
before update on public.employees
for each row execute function public.set_updated_at();

create trigger routes_set_updated_at
before update on public.routes
for each row execute function public.set_updated_at();

create trigger transport_requests_set_updated_at
before update on public.transport_requests
for each row execute function public.set_updated_at();

create or replace function public.current_profile()
returns public.profiles
language sql
stable
security definer
set search_path = public
as $$
  select p.*
  from public.profiles p
  where p.id = auth.uid();
$$;

create or replace function public.is_global_admin()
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
      and p.role = 'global_admin'
      and p.is_active
  );
$$;

create or replace function public.is_company_admin(company uuid)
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
      and p.company_id = company
      and p.role = 'admin'
      and p.is_active
  );
$$;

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
  );
$$;

alter table public.companies enable row level security;
alter table public.profiles enable row level security;
alter table public.employees enable row level security;
alter table public.routes enable row level security;
alter table public.company_routes enable row level security;
alter table public.transport_requests enable row level security;

create policy companies_select
on public.companies for select
to authenticated
using (
  public.is_global_admin()
  or id in (
    select p.company_id
    from public.profiles p
    where p.id = auth.uid()
      and p.is_active
  )
);

create policy companies_admin_update
on public.companies for update
to authenticated
using (public.is_company_admin(id))
with check (public.is_company_admin(id));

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
);

create policy profiles_update_own
on public.profiles for update
to authenticated
using (id = auth.uid() and is_active)
with check (
  id = auth.uid()
  and role = (public.current_profile()).role
  and company_id = (public.current_profile()).company_id
  and is_active = (public.current_profile()).is_active
);

create policy profiles_admin_update
on public.profiles for update
to authenticated
using (
  company_id is not null
  and public.is_company_admin(company_id)
)
with check (
  company_id is not null
  and public.is_company_admin(company_id)
  and role = 'operator'
);

create policy employees_select
on public.employees for select
to authenticated
using (
  public.is_global_admin()
  or (
    public.is_active_profile()
    and company_id in (
      select p.company_id
      from public.profiles p
      where p.id = auth.uid()
    )
  )
);

create policy employees_admin_write
on public.employees for all
to authenticated
using (
  public.is_global_admin()
  or public.is_company_admin(company_id)
)
with check (
  public.is_global_admin()
  or public.is_company_admin(company_id)
);

create policy routes_select
on public.routes for select
to authenticated
using (
  public.is_active_profile()
  and (
    public.is_global_admin()
    or (
      is_active
      and id in (
        select cr.route_id
        from public.company_routes cr
        join public.profiles p on p.company_id = cr.company_id
        where p.id = auth.uid()
          and p.is_active
          and cr.is_active
      )
    )
  )
);

create policy routes_global_admin_write
on public.routes for all
to authenticated
using (public.is_global_admin())
with check (public.is_global_admin());

create policy company_routes_select
on public.company_routes for select
to authenticated
using (
  public.is_global_admin()
  or public.is_company_admin(company_id)
  or company_id in (
    select p.company_id
    from public.profiles p
    where p.id = auth.uid()
      and p.is_active
  )
);

create policy company_routes_write
on public.company_routes for all
to authenticated
using (
  public.is_global_admin()
  or public.is_company_admin(company_id)
)
with check (
  public.is_global_admin()
  or public.is_company_admin(company_id)
);

create policy transport_requests_select
on public.transport_requests for select
to authenticated
using (
  public.is_global_admin()
  or (
    public.is_active_profile()
    and (
      profile_id = auth.uid()
      or public.is_company_admin(company_id)
    )
  )
);

create policy transport_requests_insert
on public.transport_requests for insert
to authenticated
with check (
  public.is_active_profile()
  and profile_id = auth.uid()
  and company_id in (
    select p.company_id
    from public.profiles p
    where p.id = auth.uid()
      and p.is_active
      and p.role in ('operator', 'admin')
  )
  and exists (
    select 1
    from public.company_routes cr
    join public.routes r on r.id = cr.route_id
    where cr.company_id = transport_requests.company_id
      and cr.route_id = transport_requests.route_id
      and cr.is_active
      and r.is_active
  )
);

create policy transport_requests_admin_update
on public.transport_requests for update
to authenticated
using (
  public.is_global_admin()
  or public.is_company_admin(company_id)
)
with check (
  public.is_global_admin()
  or public.is_company_admin(company_id)
);

create or replace function public.can_request_transport(
  p_company_id uuid,
  p_travel_date date
)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  cutoff time;
begin
  select c.request_cutoff_time
  into cutoff
  from public.companies c
  where c.id = p_company_id
    and c.is_active;

  if cutoff is null then
    return false;
  end;

  return (
    p_travel_date > (now() at time zone 'America/La_Paz')::date
    or (
      p_travel_date = (now() at time zone 'America/La_Paz')::date
      and (now() at time zone 'America/La_Paz')::time <= cutoff
    )
  );
end;
$$;

revoke all on function public.can_request_transport(uuid, date)
  from public, anon, authenticated;

create or replace function public.validate_transport_request()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.can_request_transport(new.company_id, new.travel_date) then
    raise exception 'La solicitud excede la hora limite o la empresa no acepta traslados';
  end;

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

create trigger validate_transport_request_before_write
before insert on public.transport_requests
for each row execute function public.validate_transport_request();
