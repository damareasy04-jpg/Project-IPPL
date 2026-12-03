-- Create indexes and audit triggers.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create index if not exists loan_requests_borrower_created_idx on public.loan_requests (borrower_id, created_at desc);
create index if not exists loan_requests_status_idx on public.loan_requests (status);
create unique index if not exists one_pending_return_per_loan
    on public.return_requests (loan_id)
    where status = 'Menunggu Cek';
create index if not exists bookings_room_dates_idx on public.bookings (room_name, start_date, end_date);
create index if not exists bookings_borrower_created_idx on public.bookings (borrower_id, created_at desc);
create index if not exists notifications_recipient_created_idx on public.notifications (recipient_id, created_at desc);
create index if not exists fines_borrower_status_idx on public.fines (borrower_id, status);

drop trigger if exists profiles_audit on public.profiles;
create trigger profiles_audit
    after insert or update or delete on public.profiles
    for each row execute function public.write_audit_event();
drop trigger if exists assets_audit on public.assets;
create trigger assets_audit
    after insert or update or delete on public.assets
    for each row execute function public.write_audit_event();
drop trigger if exists rooms_audit on public.rooms;
create trigger rooms_audit
    after insert or update or delete on public.rooms
    for each row execute function public.write_audit_event();
drop trigger if exists loan_requests_audit on public.loan_requests;
create trigger loan_requests_audit
    after insert or update or delete on public.loan_requests
    for each row execute function public.write_audit_event();
drop trigger if exists loan_items_audit on public.loan_items;
create trigger loan_items_audit
    after insert or update or delete on public.loan_items
    for each row execute function public.write_audit_event();
drop trigger if exists return_requests_audit on public.return_requests;
create trigger return_requests_audit
    after insert or update or delete on public.return_requests
    for each row execute function public.write_audit_event();
drop trigger if exists return_items_audit on public.return_items;
create trigger return_items_audit
    after insert or update or delete on public.return_items
    for each row execute function public.write_audit_event();
drop trigger if exists bookings_audit on public.bookings;
create trigger bookings_audit
    after insert or update or delete on public.bookings
    for each row execute function public.write_audit_event();
drop trigger if exists fines_audit on public.fines;
create trigger fines_audit
    after insert or update or delete on public.fines
    for each row execute function public.write_audit_event();
drop trigger if exists fine_payments_audit on public.fine_payments;
create trigger fine_payments_audit
    after insert or update or delete on public.fine_payments
    for each row execute function public.write_audit_event();
