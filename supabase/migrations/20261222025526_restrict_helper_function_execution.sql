begin;

revoke execute on function public.current_profile() from public, anon;
grant execute on function public.current_profile() to authenticated;

revoke execute on function public.is_active_profile() from public, anon;
grant execute on function public.is_active_profile() to authenticated;

revoke execute on function public.is_company_admin(uuid) from public, anon;
grant execute on function public.is_company_admin(uuid) to authenticated;

revoke execute on function public.is_global_admin() from public, anon;
grant execute on function public.is_global_admin() to authenticated;

revoke all on function public.rls_auto_enable()
  from public, anon, authenticated;
revoke all on function public.validate_employee_profile_link()
  from public, anon, authenticated;
revoke all on function public.validate_trip()
  from public, anon, authenticated;

commit;
