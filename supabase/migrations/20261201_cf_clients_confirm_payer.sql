-- Confirmação de aula para quem paga (ex.: a mãe de uma criança). Só adiciona uma coluna.
alter table public.cf_clients add column if not exists confirm_payer boolean not null default false;
comment on column public.cf_clients.confirm_payer is 'Confirmação de aula vai para quem paga (responsável) em vez do próprio cliente';
