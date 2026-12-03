-- Enable RLS and permissions for the cloud workflow additions.
-- Run after 23_cloud_workflow_functions.sql.

alter table public.issue_reports enable row level security;
alter table public.announcements enable row level security;
alter table public.procurement_requests enable row level security;

drop policy if exists "issue_reports_read_owner_or_admin" on public.issue_reports;
create policy "issue_reports_read_owner_or_admin" on public.issue_reports
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists "issue_reports_admin_manage" on public.issue_reports;
create policy "issue_reports_admin_manage" on public.issue_reports
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "announcements_read_authenticated" on public.announcements;
create policy "announcements_read_authenticated" on public.announcements
    for select to authenticated using (true);

drop policy if exists "announcements_admin_manage" on public.announcements;
create policy "announcements_admin_manage" on public.announcements
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "procurement_admin_manage" on public.procurement_requests;
create policy "procurement_admin_manage" on public.procurement_requests
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "bookings_cancel_own_pending" on public.bookings;
create policy "bookings_cancel_own_pending" on public.bookings
    for update to authenticated
    using (
        borrower_id = (select auth.uid())
        and status in ('Menunggu Persetujuan', 'Disetujui')
        and start_date > (now() at time zone 'Asia/Jakarta')::date
    )
    with check (borrower_id = (select auth.uid()) and status = 'Dibatalkan');

revoke update on public.profiles from authenticated;
grant update (phone, nim, name, email, role, status, program_study, suspended_until, details, updated_at)
    on public.profiles to authenticated;
grant select, update on public.profiles to service_role;

grant select, update on public.loan_items to authenticated;
grant select, insert, update on public.issue_reports to authenticated;
grant select, insert, update on public.fine_payments to authenticated;
grant select, insert, update, delete on public.announcements, public.procurement_requests to authenticated;
grant usage, select on sequence public.fine_reference_seq, public.issue_reference_seq, public.procurement_reference_seq to authenticated;
grant execute on function public.settle_fine_cash(uuid) to authenticated;
grant execute on function public.refresh_overdue_loans() to authenticated;
grant execute on function public.create_return_request(uuid, jsonb, text) to authenticated;
grant execute on function public.review_return_request(uuid, jsonb, text) to authenticated;
grant execute on function public.submit_fine_payment(uuid, text, text) to authenticated;
grant execute on function public.review_fine_payment(uuid, text, text) to authenticated;
grant execute on function public.create_issue_report(text, text, text, text, date, integer, text, text) to authenticated;
grant execute on function public.advance_issue_report(uuid, integer, jsonb) to authenticated;

drop trigger if exists issue_reports_audit on public.issue_reports;
create trigger issue_reports_audit
    after insert or update or delete on public.issue_reports
    for each row execute function public.write_audit_event();

drop trigger if exists announcements_audit on public.announcements;
create trigger announcements_audit
    after insert or update or delete on public.announcements
    for each row execute function public.write_audit_event();

drop trigger if exists procurement_requests_audit on public.procurement_requests;
create trigger procurement_requests_audit
    after insert or update or delete on public.procurement_requests
    for each row execute function public.write_audit_event();
