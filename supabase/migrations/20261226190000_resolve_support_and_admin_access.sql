begin;

alter table public.support_cases
  add column resolved_at timestamptz,
  add column resolved_by uuid references public.profiles(id) on delete set null;

-- Check access using the current authenticated profile, including company boundaries.
create or replace function public.can_access_support_case(p_case_id uuid, p_write boolean default false)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.support_cases c
    join public.profiles p on p.id = auth.uid() and p.is_active
    where c.id = p_case_id
      and (not p_write or (c.status <> 'resolved'
        and (p.role <> 'employee' or c.status = 'chat_open')))
      and (c.passenger_profile_id = p.id
        or p.role = 'global_admin'
        or (p.role = 'admin' and p.company_id = c.company_id)
        or (p.role = 'operator' and p.company_id = c.company_id
          and (c.assigned_to is null or c.assigned_to = p.id)))
  );
$$;

revoke all on function public.can_access_support_case(uuid, boolean) from public;
grant execute on function public.can_access_support_case(uuid, boolean) to authenticated;

drop policy support_cases_select on public.support_cases;
create policy support_cases_select on public.support_cases for select to authenticated
using (public.can_access_support_case(id, false));

drop policy support_messages_select_participants on public.support_messages;
create policy support_messages_select_participants on public.support_messages
for select to authenticated using (public.can_access_support_case(case_id, false));

drop policy support_messages_insert_participants on public.support_messages;
create policy support_messages_insert_participants on public.support_messages
for insert to authenticated with check (
  sender_profile_id = auth.uid() and public.can_access_support_case(case_id, true)
);

create or replace function public.validate_support_message()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  actor public.profiles;
  target public.support_cases;
begin
  select p.* into actor from public.profiles p
  where p.id = auth.uid() and p.is_active;
  if actor.id is null or new.sender_profile_id is distinct from actor.id then
    raise exception 'El usuario no está activo o no puede enviar este mensaje';
  end if;
  select c.* into target from public.support_cases c
  where c.id = new.case_id for update;
  if target.id is null or target.status = 'resolved' then
    raise exception 'El reporte no existe o ya está resuelto';
  end if;
  if actor.role = 'employee' then
    if target.passenger_profile_id is distinct from actor.id
      or target.employee_id is distinct from actor.employee_id
      or target.company_id is distinct from actor.company_id
      or target.status <> 'chat_open' then
      raise exception 'Solo puedes responder a tus chats abiertos';
    end if;
  elsif actor.role = 'operator' then
    if target.company_id is distinct from actor.company_id
      or (target.assigned_to is not null and target.assigned_to <> actor.id) then
      raise exception 'Este reporte pertenece a otro conductor o empresa';
    end if;
  elsif actor.role = 'admin' then
    if target.company_id is distinct from actor.company_id then
      raise exception 'Este reporte pertenece a otra empresa';
    end if;
  elsif actor.role <> 'global_admin' then
    raise exception 'Este perfil no puede responder reportes';
  end if;

  if actor.role = 'operator' and target.assigned_to is null then
    update public.support_cases set assigned_to = actor.id,
      status = 'chat_open', updated_at = now() where id = target.id;
  elsif actor.role in ('admin', 'global_admin') and target.status = 'awaiting_response' then
    update public.support_cases set status = 'chat_open', updated_at = now()
      where id = target.id;
  end if;
  return new;
end;
$$;

create or replace function public.resolve_support_case(p_case_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  target public.support_cases;
begin
  select c.* into target from public.support_cases c
  where c.id = p_case_id for update;
  if target.id is null or not public.can_access_support_case(p_case_id, false) then
    raise exception 'No tienes acceso a este reporte';
  end if;
  if target.status = 'resolved' then return; end if;
  update public.support_cases set status = 'resolved', resolved_at = now(),
    resolved_by = auth.uid(), updated_at = now() where id = p_case_id;
end;
$$;

revoke all on function public.resolve_support_case(uuid) from public;
grant execute on function public.resolve_support_case(uuid) to authenticated;

drop policy support_attachments_select_participants on storage.objects;
create policy support_attachments_select_participants on storage.objects
for select to authenticated using (
  bucket_id = 'support-attachments'
  and exists (select 1 from public.support_cases c
    where c.id::text = (storage.foldername(name))[1]
      and public.can_access_support_case(c.id, false))
);

drop policy support_attachments_insert_participants on storage.objects;
create policy support_attachments_insert_participants on storage.objects
for insert to authenticated with check (
  bucket_id = 'support-attachments'
  and (storage.foldername(name))[2] = auth.uid()::text
  and exists (select 1 from public.support_cases c
    where c.id::text = (storage.foldername(name))[1]
      and public.can_access_support_case(c.id, true))
);

commit;
