begin;

create table public.driver_locations (
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  latitude double precision not null,
  longitude double precision not null,
  heading double precision,
  speed double precision,
  is_tracking boolean not null default true,
  updated_at timestamptz not null default now()
);

create index driver_locations_company_tracking_idx
  on public.driver_locations(company_id, is_tracking, updated_at desc);

create trigger driver_locations_set_updated_at
before update on public.driver_locations
for each row execute function public.set_updated_at();

alter table public.driver_locations enable row level security;
grant select, insert, update on public.driver_locations to authenticated;

create policy driver_locations_select on public.driver_locations
for select to authenticated using (
  public.is_active_profile() and (
    profile_id = auth.uid()
    or public.is_global_admin()
    or (
      (public.current_profile()).role = 'admin'
      and company_id = (public.current_profile()).company_id
    )
  )
);

create policy driver_locations_insert_operator on public.driver_locations
for insert to authenticated with check (
  public.is_active_profile()
  and (public.current_profile()).role = 'operator'
  and profile_id = auth.uid()
  and company_id = (public.current_profile()).company_id
);

create policy driver_locations_update_operator on public.driver_locations
for update to authenticated using (
  public.is_active_profile()
  and (public.current_profile()).role = 'operator'
  and profile_id = auth.uid()
  and company_id = (public.current_profile()).company_id
) with check (
  public.is_active_profile()
  and (public.current_profile()).role = 'operator'
  and profile_id = auth.uid()
  and company_id = (public.current_profile()).company_id
);

do $$ begin
  if not exists (select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'driver_locations') then
    alter publication supabase_realtime add table public.driver_locations;
  end if;
end $$;

commit;
