-- Create the booking table and its reference sequence.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create sequence if not exists public.booking_reference_seq;


create table if not exists public.bookings (
    id uuid primary key default gen_random_uuid(),
    reference_code text not null unique default
        ('BKG-' || lpad(nextval('public.booking_reference_seq')::text, 3, '0')),
    borrower_id uuid not null references public.profiles(id),
    room_name text not null references public.rooms(name),
    start_date date not null,
    end_date date not null,
    start_time time not null,
    end_time time not null,
    participants integer not null check (participants > 0),
    person_in_charge text not null,
    contact text not null,
    purpose text not null,
    status text not null default 'Menunggu Persetujuan'
        check (status in ('Menunggu Persetujuan', 'Disetujui', 'Ditolak', 'Dibatalkan', 'Selesai', 'Tidak Digunakan')),
    rejection_reason text,
    reviewed_by uuid references public.profiles(id),
    reviewed_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (end_date >= start_date),
    check (end_time > start_time)
);
