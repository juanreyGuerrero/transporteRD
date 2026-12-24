begin;

create table public.support_cases (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  trip_id uuid not null references public.trips(id) on delete cascade,
  employee_id uuid not null,
  passenger_profile_id uuid not null references public.profiles(id),
  assigned_to uuid references public.profiles(id),
  subject text not null check (btrim(subject) <> ''),
  description text not null check (btrim(description) <> ''),
  status text not null default 'awaiting_response'
    check (status in ('awaiting_response', 'chat_open', 'resolved')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (company_id, employee_id)
    references public.employees(company_id, id)
);

create index support_cases_company_created_idx
  on public.support_cases(company_id, created_at desc);
create index support_cases_passenger_created_idx
  on public.support_cases(passenger_profile_id, created_at desc);

create table public.support_messages (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.support_cases(id) on delete cascade,
  sender_profile_id uuid not null references public.profiles(id),
  body text,
  attachment_path text,
  attachment_name text,
  content_type text,
  created_at timestamptz not null default now(),
  check (coalesce(btrim(body), '') <> '' or attachment_path is not null),
  check (
    (attachment_path is null and attachment_name is null and content_type is null)
    or (attachment_path is not null and attachment_name is not null
      and content_type in ('image/jpeg', 'image/png', 'image/webp', 'image/heic'))
  )
);

create index support_messages_case_created_idx
  on public.support_messages(case_id, created_at);

alter table public.support_cases enable row level security;
alter table public.support_messages enable row level security;
grant select, insert on public.support_cases to authenticated;
grant select, insert on public.support_messages to authenticated;

create policy support_cases_select on public.support_cases
for select to authenticated using (
  public.is_active_profile() and (
    passenger_profile_id = auth.uid()
    or public.is_global_admin()
    or (
      (public.current_profile()).role in ('operator', 'admin')
      and company_id = (public.current_profile()).company_id
      and (assigned_to is null or assigned_to = auth.uid())
    )
  )
);

create policy support_cases_insert_passenger on public.support_cases
for insert to authenticated with check (
  public.is_active_profile()
  and (public.current_profile()).role = 'employee'
  and passenger_profile_id = auth.uid()
  and company_id = (public.current_profile()).company_id
  and employee_id = (public.current_profile()).employee_id
  and exists (
    select 1 from public.trips t
    where t.id = trip_id
      and t.company_id = support_cases.company_id
      and t.employee_id = support_cases.employee_id
      and t.created_by = auth.uid()
      and t.voided_at is null
  )
);

create policy support_messages_select_participants on public.support_messages
for select to authenticated using (
  public.is_active_profile() and exists (
    select 1 from public.support_cases c
    where c.id = case_id and (
      c.passenger_profile_id = auth.uid()
      or public.is_global_admin()
      or (
        (public.current_profile()).role in ('operator', 'admin')
        and c.company_id = (public.current_profile()).company_id
        and (c.assigned_to is null or c.assigned_to = auth.uid())
      )
    )
  )
);

create policy support_messages_insert_participants on public.support_messages
for insert to authenticated with check (
  public.is_active_profile()
  and sender_profile_id = auth.uid()
  and exists (
    select 1 from public.support_cases c
    where c.id = case_id and (
      c.passenger_profile_id = auth.uid()
      or public.is_global_admin()
      or (
        (public.current_profile()).role in ('operator', 'admin')
        and c.company_id = (public.current_profile()).company_id
        and (c.assigned_to is null or c.assigned_to = auth.uid())
      )
    )
  )
);

create or replace function public.validate_support_message()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  actor public.profiles;
  target public.support_cases;
begin
  select p.* into actor from public.profiles p
  where p.id = auth.uid() and p.is_active;
  if actor.id is null or new.sender_profile_id is distinct from auth.uid() then
    raise exception 'El usuario no está activo o no puede enviar este mensaje';
  end if;

  select c.* into target from public.support_cases c
  where c.id = new.case_id for update;
  if target.id is null then
    raise exception 'El reporte no existe';
  end if;

  if actor.role = 'employee' then
    if target.passenger_profile_id is distinct from actor.id
      or target.employee_id is distinct from actor.employee_id
      or target.company_id is distinct from actor.company_id
      or target.status = 'resolved' then
      raise exception 'Solo puedes responder a tus reportes abiertos';
    end if;
  elsif actor.role in ('operator', 'admin') then
    if target.company_id is distinct from actor.company_id
      or (target.assigned_to is not null and target.assigned_to <> actor.id) then
      raise exception 'Este reporte pertenece a otro conductor o empresa';
    end if;
    if target.assigned_to is null then
      update public.support_cases set assigned_to = actor.id,
        status = 'chat_open', updated_at = now() where id = target.id;
    end if;
  elsif actor.role = 'global_admin' then
    if target.assigned_to is null then
      update public.support_cases set assigned_to = actor.id,
        status = 'chat_open', updated_at = now() where id = target.id;
    elsif target.assigned_to <> actor.id then
      raise exception 'Este reporte ya está asignado a otro conductor';
    end if;
  else
    raise exception 'Este perfil no puede responder reportes';
  end if;
  return new;
end;
$$;

create trigger validate_support_message_before_insert
before insert on public.support_messages
for each row execute function public.validate_support_message();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('support-attachments', 'support-attachments', false, 5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic'])
on conflict (id) do update set public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create policy support_attachments_select_participants on storage.objects
for select to authenticated using (
  bucket_id = 'support-attachments' and exists (
    select 1 from public.support_cases c
    where c.id::text = (storage.foldername(name))[1]
      and (c.passenger_profile_id = auth.uid() or public.is_global_admin()
        or ((public.current_profile()).role in ('operator', 'admin')
          and c.company_id = (public.current_profile()).company_id
          and (c.assigned_to is null or c.assigned_to = auth.uid())))
  )
);

create policy support_attachments_insert_participants on storage.objects
for insert to authenticated with check (
  bucket_id = 'support-attachments' and exists (
    select 1 from public.support_cases c
    where c.id::text = (storage.foldername(name))[1]
      and (c.passenger_profile_id = auth.uid() or public.is_global_admin()
        or ((public.current_profile()).role in ('operator', 'admin')
          and c.company_id = (public.current_profile()).company_id
          and (c.assigned_to is null or c.assigned_to = auth.uid())))
  )
);

do $$ begin
  if not exists (select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'support_cases') then
    alter publication supabase_realtime add table public.support_cases;
  end if;
  if not exists (select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'support_messages') then
    alter publication supabase_realtime add table public.support_messages;
  end if;
end $$;

commit;
