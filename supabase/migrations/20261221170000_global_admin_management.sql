create policy companies_global_admin_insert
on public.companies for insert
to authenticated
with check (public.is_global_admin());

create policy companies_global_admin_update
on public.companies for update
to authenticated
using (public.is_global_admin())
with check (public.is_global_admin());

create policy profiles_global_admin_insert
on public.profiles for insert
to authenticated
with check (
  public.is_global_admin()
  and id <> auth.uid()
  and role in ('operator', 'admin')
  and exists (
    select 1
    from public.companies c
    where c.id = company_id
      and c.is_active
  )
);

create policy profiles_global_admin_update
on public.profiles for update
to authenticated
using (
  public.is_global_admin()
  and id <> auth.uid()
  and role in ('operator', 'admin')
)
with check (
  public.is_global_admin()
  and id <> auth.uid()
  and role in ('operator', 'admin')
  and exists (
    select 1
    from public.companies c
    where c.id = company_id
      and c.is_active
  )
);
