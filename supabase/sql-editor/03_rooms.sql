-- Create and seed the rooms table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create table if not exists public.rooms (
    name text primary key,
    capacity integer not null check (capacity > 0),
    is_active boolean not null default true,
    details jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);


insert into public.rooms (name, capacity)
values
    ('Lab Pemrograman', 40),
    ('Lab Jaringan', 30),
    ('Lab Komputasi', 20),
    ('Lab IoT', 25),
    ('Ruang Admin', 1)
on conflict (name) do nothing;
