-- Painel master: mostra por onde cada conta paga (Apple, site/Asaas, cortesia ou ainda não pagou).
-- Só leitura; nenhuma tabela é alterada.

create or replace function public._cf_pay_via(p_owner uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select case
    when s.owner_id is null then jsonb_build_object('via', 'nenhum')
    when s.status = 'courtesy' then jsonb_build_object('via', 'cortesia')
    when s.apple_original_transaction_id is not null then jsonb_build_object(
      'via', case when s.apple_environment = 'Sandbox' then 'apple_teste' else 'apple' end,
      'product', s.apple_product_id,
      'since', (select min(e.received_at) from public.cf_apple_events e
                where e.original_transaction_id = s.apple_original_transaction_id),
      'last_event', (select e.notification_type from public.cf_apple_events e
                     where e.original_transaction_id = s.apple_original_transaction_id
                     order by e.received_at desc limit 1))
    when s.asaas_subscription_id is not null then jsonb_build_object(
      'via', 'site',
      'paid', (select count(*) from public.cf_saas_payments p
               where p.owner_id = s.owner_id and p.status in ('received', 'confirmed')))
    else jsonb_build_object('via', 'nenhum')
  end
  from (select 1) one
  left join public.cf_subscriptions s on s.owner_id = p_owner;
$$;

revoke all on function public._cf_pay_via(uuid) from public, anon, authenticated;

create or replace function public.cf_admin_accounts(p_q text default null, p_filter text default 'all',
  p_limit integer default 100, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare r jsonb;
begin
  perform public._cf_admin_guard();
  select coalesce(jsonb_agg(to_jsonb(x) || jsonb_build_object('pay', public._cf_pay_via(x.owner_id))
                            order by x.created_at desc), '[]'::jsonb) into r from (
    select * from public._cf_accounts() a
    where (p_q is null or p_q = '' or a.email ilike '%' || p_q || '%' or coalesce(a.profession, '') ilike '%' || p_q || '%')
      and case p_filter
            when 'trial' then a.state = 'trialing'
            when 'paying' then a.status = 'active' and a.state = 'active'
            when 'late' then a.state = 'grace'
            when 'readonly' then a.state = 'read_only'
            when 'internal' then a.internal
            else true end
    order by a.created_at desc
    limit least(greatest(p_limit, 1), 500) offset greatest(p_offset, 0)
  ) x;
  return r;
end $function$;

create or replace function public.cf_admin_account_detail(p_owner uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare r jsonb;
begin
  perform public._cf_admin_guard();
  select jsonb_build_object(
    'account', (select to_jsonb(a) || jsonb_build_object('pay', public._cf_pay_via(a.owner_id))
                from public._cf_accounts() a where a.owner_id = p_owner),
    'usage', (select coalesce(jsonb_agg(jsonb_build_object('event', e.event, 'day', e.day, 'platform', e.platform)
                order by e.day desc, e.event), '[]'::jsonb)
              from (select * from public.cf_usage_events where owner_id = p_owner order by day desc limit 60) e),
    'support', (select coalesce(jsonb_agg(jsonb_build_object('message', s.message, 'platform', s.platform,
                'app_version', s.app_version, 'created_at', s.created_at) order by s.created_at desc), '[]'::jsonb)
              from public.cf_support_requests s where s.owner_id = p_owner),
    'log', (select coalesce(jsonb_agg(jsonb_build_object('action', l.action, 'detail', l.detail,
                'created_at', l.created_at) order by l.created_at desc), '[]'::jsonb)
              from (select * from public.cf_admin_log where target_id = p_owner order by created_at desc limit 30) l)
  ) into r;
  return r;
end $function$;
