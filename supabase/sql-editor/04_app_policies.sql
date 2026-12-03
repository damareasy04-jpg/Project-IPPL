-- Create and seed the application policy table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create table if not exists public.app_policies (
    id smallint primary key default 1 check (id = 1),
    config jsonb not null default '{}'::jsonb,
    updated_by uuid references public.profiles(id),
    updated_at timestamptz not null default now()
);

insert into public.app_policies (id, config)
values (1, '{
    "durasiUmum": 3,
    "durasiTinggi": 1,
    "durasiTA": 14,
    "maksMhs": 3,
    "dendaHari": 5000,
    "dendaMaks": 100000,
    "jamBuka": "08:00",
    "jamTutup": "16:00",
    "batasAjuan": "15:00",
    "ambangTinggi": 5000000,
    "maksBooking": 3,
    "libur": []
}'::jsonb)
on conflict (id) do nothing;
