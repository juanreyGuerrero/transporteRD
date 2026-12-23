alter table public.companies
  add column if not exists archived_at timestamptz;

alter table public.employees
  add column if not exists archived_at timestamptz;

alter table public.profiles
  add column if not exists archived_at timestamptz;
