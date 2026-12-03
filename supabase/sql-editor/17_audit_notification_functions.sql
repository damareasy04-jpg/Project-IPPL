-- Create audit and notification functions and triggers.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create or replace function public.write_audit_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    row_data jsonb;
begin
    if tg_op = 'DELETE' then
        row_data := to_jsonb(old);
    else
        row_data := to_jsonb(new);
    end if;

    insert into public.audit_events (actor_id, action, table_name, record_id, details)
    values (
        (select auth.uid()),
        tg_op,
        tg_table_name,
        coalesce(row_data ->> 'id', row_data ->> 'reference_code', row_data ->> 'name'),
        row_data
    );

    if tg_op = 'DELETE' then return old; end if;
    return new;
end;
$$;

create or replace function public.notify_request_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    request_code text;
    user_id uuid;
    new_status text;
    notification_title text;
    notification_description text;
    target_view text;
begin
    request_code := coalesce(new.reference_code, new.id::text);
    user_id := new.borrower_id;
    new_status := new.status;
    target_view := case when tg_table_name = 'bookings' then 'bookings' else 'loans' end;

    if tg_op = 'INSERT' then
        notification_title := case when tg_table_name = 'bookings' then 'Booking ruang baru' else 'Pengajuan peminjaman baru' end;
        notification_description := 'Permintaan ' || request_code || ' menunggu persetujuan.';
        insert into public.notifications (recipient_role, title, description, view_key, data)
        values ('Admin', notification_title, notification_description, target_view, jsonb_build_object('request_id', new.id));
    elsif old.status is distinct from new.status then
        notification_title := case when tg_table_name = 'bookings' then 'Status booking diperbarui' else 'Status peminjaman diperbarui' end;
        notification_description := request_code || ' berubah menjadi ' || new_status || '.';
        insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
        values (user_id, 'Mahasiswa', notification_title, notification_description, target_view, jsonb_build_object('request_id', new.id, 'status', new_status));
    end if;

    return new;
end;
$$;

drop trigger if exists loan_requests_notify_change on public.loan_requests;
create trigger loan_requests_notify_change
    after insert or update of status on public.loan_requests
    for each row execute function public.notify_request_change();

drop trigger if exists bookings_notify_change on public.bookings;
create trigger bookings_notify_change
    after insert or update of status on public.bookings
    for each row execute function public.notify_request_change();
