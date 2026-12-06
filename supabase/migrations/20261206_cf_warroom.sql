-- War Room do Léguno: avisos contínuos ao Daniel (visitas, instalações, contas novas,
-- mudanças de plano e problemas). Só cria tabelas e funções novas.

-- Visitas ao site e ao app, e primeiras aberturas do app no celular (instalações).
-- Não guarda nome, e-mail, IP nem nada que identifique a pessoa.
create table if not exists public.cf_warroom_visits (
  id bigserial primary key,
  at timestamptz not null default now(),
  kind text not null check (kind in ('visita_site', 'visita_app', 'instalacao')),
  platform text,
  page text,
  referrer text
);
create index if not exists cf_warroom_visits_at on public.cf_warroom_visits (at desc);
alter table public.cf_warroom_visits enable row level security; -- grava só pela função abaixo

-- Marcadores do War Room (até onde já avisou, último estado de cada verificação).
create table if not exists public.cf_warroom_state (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);
alter table public.cf_warroom_state enable row level security;

-- E-mails enviados pelo War Room (para respeitar o limite diário de e-mails).
create table if not exists public.cf_warroom_mails (
  id bigserial primary key,
  at timestamptz not null default now(),
  subject text,
  urgent boolean not null default false
);
alter table public.cf_warroom_mails enable row level security;

-- Site e app avisam uma visita. Aberto a quem não fez login.
-- Proteção: no máximo 1.500 registros por hora no total.
create or replace function public.cf_track_visit(p_kind text, p_platform text default null, p_page text default null, p_referrer text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_kind not in ('visita_site', 'visita_app', 'instalacao') then return; end if;
  if (select count(*) from public.cf_warroom_visits where at > now() - interval '1 hour') >= 1500 then return; end if;
  insert into public.cf_warroom_visits (kind, platform, page, referrer)
  values (p_kind, left(p_platform, 20), left(p_page, 80), left(regexp_replace(coalesce(p_referrer, ''), '^https?://([^/?#]+).*$', '\1'), 80));
end;
$$;
revoke all on function public.cf_track_visit(text, text, text, text) from public;
grant execute on function public.cf_track_visit(text, text, text, text) to anon, authenticated;

-- Limpeza: visitas com mais de 90 dias.
create or replace function public.cf_warroom_cleanup()
returns void language sql security definer set search_path = public as $$
  delete from public.cf_warroom_visits where at < now() - interval '90 days';
  delete from public.cf_warroom_mails where at < now() - interval '90 days';
$$;
revoke all on function public.cf_warroom_cleanup() from public, anon, authenticated;
