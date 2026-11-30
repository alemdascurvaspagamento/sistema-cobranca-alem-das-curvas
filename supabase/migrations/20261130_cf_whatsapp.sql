-- Mensagens automáticas pelo WhatsApp oficial (Meta).
-- Só cria tabelas novas; não mexe em nenhuma tabela existente.

-- Escolhas de cada profissional + resumo do que pode ser enviado.
-- O app guarda em `payload` os próximos atendimentos e as cobranças em aberto
-- (mesma ideia do resumo da manhã). A função `cf-whatsapp-send` lê daqui.
create table if not exists public.cf_whatsapp_settings (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null default false,          -- chave geral (desligado até o profissional ligar)
  confirm_on boolean not null default true,        -- confirmação na véspera
  confirm_hour smallint not null default 18 check (confirm_hour between 6 and 22),
  charge_before_on boolean not null default true,  -- lembrete antes do vencimento
  charge_before_days smallint not null default 2 check (charge_before_days between 1 and 7),
  charge_due_on boolean not null default true,     -- lembrete no dia do vencimento
  charge_late_on boolean not null default false,   -- aviso de atraso (uma vez)
  charge_late_days smallint not null default 3 check (charge_late_days between 1 and 15),
  charge_hour smallint not null default 10 check (charge_hour between 6 and 22),
  excluded_clients uuid[] not null default '{}',   -- clientes que não recebem nada
  my_phone text,                                   -- WhatsApp do próprio profissional (mensagem de teste)
  payload jsonb,
  updated_at timestamptz not null default now()
);

alter table public.cf_whatsapp_settings enable row level security;
create policy "dono le e altera" on public.cf_whatsapp_settings
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

-- Histórico: cada mensagem enviada (ou barrada) e a resposta do cliente.
-- Só a função grava; o profissional só lê as suas.
create table if not exists public.cf_whatsapp_messages (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  client_id uuid,
  client_name text,
  kind text not null check (kind in ('confirmacao','cobranca_antes','cobranca_dia','cobranca_atraso','teste')),
  ref_key text not null,            -- o que é: data da aula, ou mês da cobrança
  ref_date date,                    -- dia da aula ou vencimento
  to_phone text,
  status text not null default 'pendente'
    check (status in ('pendente','enviada','entregue','lida','falhou','bloqueada_teste','sem_telefone')),
  wa_message_id text,
  reply text check (reply in ('confirmo','remarcar')),
  replied_at timestamptz,
  error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (owner_id, kind, ref_key)  -- nunca manda a mesma coisa duas vezes
);

create index if not exists cf_whatsapp_messages_wa_idx on public.cf_whatsapp_messages (wa_message_id);
create index if not exists cf_whatsapp_messages_owner_idx on public.cf_whatsapp_messages (owner_id, created_at desc);

alter table public.cf_whatsapp_messages enable row level security;
create policy "dono le" on public.cf_whatsapp_messages
  for select to authenticated
  using (owner_id = (select auth.uid()));

-- Roda a cada hora (minuto 1). Sem as credenciais do WhatsApp, a função não faz nada.
-- select cron.schedule('leguno-whatsapp', '1 * * * *', $$select net.http_post(
--   url := 'https://yjpxjzgvshaabjpdpbsc.supabase.co/functions/v1/cf-whatsapp-send',
--   headers := '{"Content-Type":"application/json"}'::jsonb, body := '{}'::jsonb,
--   timeout_milliseconds := 60000)$$);
