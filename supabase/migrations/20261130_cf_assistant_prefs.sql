-- Léa & Léo: preferências do assistente virtual, uma linha por profissional.
-- Tabela nova; não altera nenhuma tabela existente.
create table if not exists public.cf_assistant_prefs (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  assistant text check (assistant in ('lea', 'leo')),
  chose_later boolean not null default false,
  enabled boolean not null default true,
  animations boolean not null default true,
  motivational boolean not null default true,
  finance_alerts boolean not null default true,
  agenda_reminders boolean not null default true,
  frequency text not null default 'normal' check (frequency in ('sempre', 'normal', 'pouco')),
  minimized boolean not null default false,
  last_message_key text,
  last_message_at timestamptz,
  updated_at timestamptz not null default now()
);

alter table public.cf_assistant_prefs enable row level security;

drop policy if exists "dono le e altera" on public.cf_assistant_prefs;
create policy "dono le e altera" on public.cf_assistant_prefs
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));
