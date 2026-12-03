-- Create the profiles table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create table if not exists public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    nim text not null unique check (nim ~ '^[0-9]{8,20}$'),
    name text not null,
    email text not null unique,
    role text not null default 'Mahasiswa' check (role in ('Mahasiswa', 'Admin')),
    status text not null default 'Aktif'
        check (status in ('Aktif', 'Menunggu Verifikasi', 'Nonaktif', 'Dibekukan', 'Blacklist')),
    program_study text not null default '',
    phone text not null default '',
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
