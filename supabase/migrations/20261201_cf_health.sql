-- Saúde e Segurança do Léguno (Fase 1).
-- Só cria tabelas e funções novas. Nenhuma tabela existente é alterada.

-- Resultado de cada verificação (a cada 5 minutos). Guardamos 30 dias.
create table if not exists public.cf_health_checks (
  id bigserial primary key,
  at timestamptz not null default now(),
  check_key text not null,
  status text not null check (status in ('ok','atencao','critico','sem_dados')),
  value numeric,
  detail text
);
create index if not exists cf_health_checks_key_at on public.cf_health_checks (check_key, at desc);
create index if not exists cf_health_checks_at on public.cf_health_checks (at desc);
alter table public.cf_health_checks enable row level security; -- só o servidor e o painel de admin

-- Erros que o próprio app (site, iPhone, Android) encontrou.
create table if not exists public.cf_app_errors (
  id bigserial primary key,
  at timestamptz not null default now(),
  owner_id uuid,
  platform text,
  app_version text,
  screen text,
  message text not null,
  fingerprint text not null
);
create index if not exists cf_app_errors_at on public.cf_app_errors (at desc);
create index if not exists cf_app_errors_owner_at on public.cf_app_errors (owner_id, at desc);
alter table public.cf_app_errors enable row level security; -- grava só pela função abaixo

-- Alertas por e-mail já enviados (para não repetir o mesmo aviso).
create table if not exists public.cf_health_alerts (
  check_key text primary key,
  last_status text not null,
  last_sent_at timestamptz
);
alter table public.cf_health_alerts enable row level security;

-- O app relata um erro. Limite: 30 por pessoa por hora; mensagem cortada em 500 letras.
create or replace function public.cf_report_error(p_platform text, p_version text, p_screen text, p_message text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_msg text := left(coalesce(p_message, ''), 500);
begin
  if v_uid is null or v_msg = '' then return; end if;
  if (select count(*) from cf_app_errors where owner_id = v_uid and at > now() - interval '1 hour') >= 30 then
    return;
  end if;
  insert into cf_app_errors (owner_id, platform, app_version, screen, message, fingerprint)
  values (v_uid, left(p_platform, 20), left(p_version, 20), left(p_screen, 60), v_msg,
          md5(coalesce(left(p_platform, 20), '') || '|' || left(regexp_replace(v_msg, '[0-9]+', '#', 'g'), 160)));
end;
$$;
revoke all on function public.cf_report_error(text, text, text, text) from public, anon;
grant execute on function public.cf_report_error(text, text, text, text) to authenticated;

-- Dados internos para a verificação (só o servidor chama).
create or replace function public.cf_health_internal()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r jsonb;
begin
  select jsonb_build_object(
    'cron_failed_24h', (select count(*) from cron.job_run_details where status = 'failed' and start_time > now() - interval '24 hours'),
    'cron_last_run', (select max(start_time) from cron.job_run_details),
    'http_errors_1h', (select count(*) from net._http_response where created > now() - interval '1 hour' and (timed_out or status_code >= 500 or error_msg is not null)),
    'apple_errors_24h', (select count(*) from cf_apple_events where received_at > now() - interval '24 hours' and result ilike '%erro%'),
    'whatsapp_failed_24h', (select count(*) from cf_whatsapp_messages where created_at > now() - interval '24 hours' and status = 'falhou'),
    'app_errors_1h', (select count(*) from cf_app_errors where at > now() - interval '1 hour'),
    'app_errors_people_1h', (select count(distinct owner_id) from cf_app_errors where at > now() - interval '1 hour'),
    'app_errors_24h', (select count(*) from cf_app_errors where at > now() - interval '24 hours'),
    'admins_new_24h', (select count(*) from cf_admins where created_at > now() - interval '24 hours'),
    'admins_total', (select count(*) from cf_admins),
    'tables_without_rls', (select coalesce(jsonb_agg(c.relname), '[]'::jsonb) from pg_class c join pg_namespace n on n.oid = c.relnamespace
                           where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity),
    'db_bytes', pg_database_size(current_database())
  ) into r;
  return r;
end;
$$;
revoke all on function public.cf_health_internal() from public, anon, authenticated;
grant execute on function public.cf_health_internal() to service_role;

-- Painel do administrador: situação atual + últimas 24 horas + erros mais comuns.
create or replace function public.cf_admin_health()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not cf_is_admin() then
    raise exception 'acesso negado' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'latest', (select coalesce(jsonb_agg(x order by x.check_key), '[]'::jsonb) from (
        select distinct on (check_key) check_key, status, value, detail, at
        from cf_health_checks where at > now() - interval '2 hours'
        order by check_key, at desc) x),
    'history', (select coalesce(jsonb_agg(h order by h.hour), '[]'::jsonb) from (
        select date_trunc('hour', at) as hour,
               max(case status when 'critico' then 3 when 'atencao' then 2 when 'ok' then 1 else 0 end) as worst
        from cf_health_checks where at > now() - interval '24 hours'
        group by 1) h),
    'errors', (select coalesce(jsonb_agg(e order by e.n desc), '[]'::jsonb) from (
        select fingerprint, min(message) as message, max(platform) as platform, max(app_version) as version,
               max(screen) as screen, count(*) as n, count(distinct owner_id) as people, max(at) as last_at
        from cf_app_errors where at > now() - interval '7 days'
        group by fingerprint order by count(*) desc limit 10) e),
    'last_check', (select max(at) from cf_health_checks)
  );
end;
$$;
revoke all on function public.cf_admin_health() from public, anon;
grant execute on function public.cf_admin_health() to authenticated;

-- A cada 5 minutos (minutos 2, 7, 12...):
-- select cron.schedule('leguno-saude', '2-59/5 * * * *', $$select net.http_post(
--   url := 'https://yjpxjzgvshaabjpdpbsc.supabase.co/functions/v1/cf-health',
--   headers := '{"Content-Type":"application/json"}'::jsonb, body := '{}'::jsonb,
--   timeout_milliseconds := 30000)$$);
