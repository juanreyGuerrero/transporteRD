create policy trips_global_admin_select
on public.trips for select
to authenticated
using (public.is_global_admin());

create index trips_occurred_at_idx
  on public.trips(occurred_at desc);
