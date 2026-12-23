begin;

alter table public.employees
  add column if not exists identification_number text,
  add column if not exists phone text,
  add column if not exists email text,
  add column if not exists invitation_status text not null default 'not_invited',
  add column if not exists invitation_sent_at timestamptz;

alter table public.employees
  drop constraint if exists employees_invitation_status_check;

alter table public.employees
  add constraint employees_invitation_status_check
  check (invitation_status in ('not_invited', 'sent', 'failed'));

create unique index if not exists employees_company_identification_unique
  on public.employees(company_id, lower(btrim(identification_number)))
  where identification_number is not null and btrim(identification_number) <> '';

update public.employees
set email = lower(btrim(email))
where email is not null;

commit;
