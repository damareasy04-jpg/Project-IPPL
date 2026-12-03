-- Add pickup codes and private storage for loan attachments.
-- Run after 19_indexes_audit_triggers.sql.

alter table public.loan_requests
    add column if not exists pickup_code text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
    'loan-attachments',
    'loan-attachments',
    false,
    5242880,
    array[
        'application/pdf',
        'application/msword',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'image/jpeg',
        'image/png'
    ]
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "loan_attachments_upload_owner" on storage.objects;
create policy "loan_attachments_upload_owner" on storage.objects
    for insert to authenticated
    with check (
        bucket_id = 'loan-attachments'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    );

drop policy if exists "loan_attachments_read_owner_or_admin" on storage.objects;
create policy "loan_attachments_read_owner_or_admin" on storage.objects
    for select to authenticated
    using (
        bucket_id = 'loan-attachments'
        and (
            (storage.foldername(name))[1] = (select auth.uid())::text
            or (select public.is_admin())
        )
    );

drop policy if exists "loan_attachments_delete_owner" on storage.objects;
create policy "loan_attachments_delete_owner" on storage.objects
    for delete to authenticated
    using (
        bucket_id = 'loan-attachments'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    );
