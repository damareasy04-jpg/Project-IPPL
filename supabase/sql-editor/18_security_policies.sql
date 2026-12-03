-- Enable RLS and create access policies and grants.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

alter table public.profiles enable row level security;
alter table public.assets enable row level security;
alter table public.rooms enable row level security;
alter table public.app_policies enable row level security;
alter table public.loan_requests enable row level security;
alter table public.loan_items enable row level security;
alter table public.return_requests enable row level security;
alter table public.return_items enable row level security;
alter table public.bookings enable row level security;
alter table public.fines enable row level security;
alter table public.fine_payments enable row level security;
alter table public.notifications enable row level security;
alter table public.audit_events enable row level security;

drop policy if exists "profiles_select_owner_or_admin" on public.profiles;
create policy "profiles_select_owner_or_admin" on public.profiles
    for select to authenticated
    using (id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists "profiles_update_owner_or_admin" on public.profiles;
create policy "profiles_update_owner_or_admin" on public.profiles
    for update to authenticated
    using (id = (select auth.uid()) or (select public.is_admin()))
    with check (id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists "assets_read_authenticated" on public.assets;
create policy "assets_read_authenticated" on public.assets
    for select to authenticated using (true);
drop policy if exists "assets_admin_manage" on public.assets;
create policy "assets_admin_manage" on public.assets
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "rooms_read_authenticated" on public.rooms;
create policy "rooms_read_authenticated" on public.rooms
    for select to authenticated using (true);
drop policy if exists "rooms_admin_manage" on public.rooms;
create policy "rooms_admin_manage" on public.rooms
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "policies_read_authenticated" on public.app_policies;
create policy "policies_read_authenticated" on public.app_policies
    for select to authenticated using (true);
drop policy if exists "policies_admin_manage" on public.app_policies;
create policy "policies_admin_manage" on public.app_policies
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "loan_requests_read_owner_or_admin" on public.loan_requests;
create policy "loan_requests_read_owner_or_admin" on public.loan_requests
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists "loan_requests_cancel_own_pending" on public.loan_requests;
create policy "loan_requests_cancel_own_pending" on public.loan_requests
    for update to authenticated
    using (borrower_id = (select auth.uid()) and status = 'Menunggu Persetujuan')
    with check (borrower_id = (select auth.uid()) and status = 'Dibatalkan');
drop policy if exists "loan_requests_admin_manage" on public.loan_requests;
create policy "loan_requests_admin_manage" on public.loan_requests
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "loan_items_read_owner_or_admin" on public.loan_items;
create policy "loan_items_read_owner_or_admin" on public.loan_items
    for select to authenticated
    using (
        exists (select 1 from public.loan_requests l where l.id = loan_id and l.borrower_id = (select auth.uid()))
        or (select public.is_admin())
    );
drop policy if exists "loan_items_admin_manage" on public.loan_items;
create policy "loan_items_admin_manage" on public.loan_items
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "returns_read_owner_or_admin" on public.return_requests;
create policy "returns_read_owner_or_admin" on public.return_requests
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists "returns_create_for_self" on public.return_requests;
create policy "returns_create_for_self" on public.return_requests
    for insert to authenticated
    with check (
        borrower_id = (select auth.uid())
        and status = 'Menunggu Cek'
        and exists (
            select 1
            from public.loan_requests l
            join public.profiles p on p.id = l.borrower_id
            where l.id = loan_id
              and l.borrower_id = (select auth.uid())
              and l.status in ('Dipinjam', 'Terlambat')
              and p.role = 'Mahasiswa'
              and p.status = 'Aktif'
        )
    );
drop policy if exists "returns_admin_manage" on public.return_requests;
create policy "returns_admin_manage" on public.return_requests
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "return_items_read_owner_or_admin" on public.return_items;
create policy "return_items_read_owner_or_admin" on public.return_items
    for select to authenticated
    using (
        exists (select 1 from public.return_requests r where r.id = return_request_id and r.borrower_id = (select auth.uid()))
        or (select public.is_admin())
    );
drop policy if exists "return_items_create_on_own_return" on public.return_items;
create policy "return_items_create_on_own_return" on public.return_items
    for insert to authenticated
    with check (
        exists (
            select 1
            from public.return_requests r
            join public.loan_items li on li.loan_id = r.loan_id
            join public.profiles p on p.id = r.borrower_id
            where r.id = return_request_id
              and li.id = loan_item_id
              and r.borrower_id = (select auth.uid())
              and r.status = 'Menunggu Cek'
              and p.status = 'Aktif'
              and return_items.quantity <= li.quantity - li.returned_quantity
        )
    );
drop policy if exists "return_items_admin_manage" on public.return_items;
create policy "return_items_admin_manage" on public.return_items
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "bookings_read_owner_or_admin" on public.bookings;
create policy "bookings_read_owner_or_admin" on public.bookings
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists "bookings_create_for_self" on public.bookings;
create policy "bookings_create_for_self" on public.bookings
    for insert to authenticated
    with check (
        borrower_id = (select auth.uid())
        and status = 'Menunggu Persetujuan'
        and exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid()) and p.role = 'Mahasiswa' and p.status = 'Aktif'
        )
    );
drop policy if exists "bookings_cancel_own_pending" on public.bookings;
create policy "bookings_cancel_own_pending" on public.bookings
    for update to authenticated
    using (borrower_id = (select auth.uid()) and status = 'Menunggu Persetujuan')
    with check (borrower_id = (select auth.uid()) and status = 'Dibatalkan');
drop policy if exists "bookings_admin_manage" on public.bookings;
create policy "bookings_admin_manage" on public.bookings
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "fines_read_owner_or_admin" on public.fines;
create policy "fines_read_owner_or_admin" on public.fines
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists "fines_admin_manage" on public.fines;
create policy "fines_admin_manage" on public.fines
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "payments_read_owner_or_admin" on public.fine_payments;
create policy "payments_read_owner_or_admin" on public.fine_payments
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists "payments_create_for_self" on public.fine_payments;
create policy "payments_create_for_self" on public.fine_payments
    for insert to authenticated
    with check (
        borrower_id = (select auth.uid())
        and status = 'Menunggu Verifikasi'
        and exists (select 1 from public.fines f where f.id = fine_id and f.borrower_id = (select auth.uid()))
    );
drop policy if exists "payments_admin_manage" on public.fine_payments;
create policy "payments_admin_manage" on public.fine_payments
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "notifications_read_recipient_or_admin" on public.notifications;
create policy "notifications_read_recipient_or_admin" on public.notifications
    for select to authenticated
    using (
        recipient_id = (select auth.uid())
        or (recipient_role = 'Admin' and (select public.is_admin()))
    );
drop policy if exists "notifications_mark_own_read" on public.notifications;
create policy "notifications_mark_own_read" on public.notifications
    for update to authenticated
    using (recipient_id = (select auth.uid()))
    with check (recipient_id = (select auth.uid()));
drop policy if exists "notifications_admin_mark_read" on public.notifications;
create policy "notifications_admin_mark_read" on public.notifications
    for update to authenticated
    using (recipient_role = 'Admin' and (select public.is_admin()))
    with check (recipient_role = 'Admin' and (select public.is_admin()));

drop policy if exists "audit_events_admin_read" on public.audit_events;
create policy "audit_events_admin_read" on public.audit_events
    for select to authenticated
    using ((select public.is_admin()));

grant select, update on public.profiles to authenticated;
grant select, update on public.profiles to service_role;
grant select, insert, update, delete on public.assets, public.rooms, public.app_policies to authenticated;
grant select, update, delete on public.loan_requests, public.loan_items to authenticated;
grant select, insert, update, delete on public.return_requests, public.return_items to authenticated;
grant select, insert, update, delete on public.bookings to authenticated;
grant select, insert, update, delete on public.fines, public.fine_payments to authenticated;
grant select on public.notifications, public.audit_events to authenticated;
grant update (read_at) on public.notifications to authenticated;
grant usage, select on sequence public.loan_reference_seq, public.booking_reference_seq to authenticated;
