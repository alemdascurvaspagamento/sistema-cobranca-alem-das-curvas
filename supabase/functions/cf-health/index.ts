// Saúde e Segurança do Léguno (Fase 1).
//
// Roda a cada 5 minutos (pg_cron). Faz as verificações, guarda o resultado em
// cf_health_checks e manda e-mail ao administrador quando algo fica vermelho
// (no máximo um e-mail a cada 6 horas para o mesmo problema).
//
// Só lê e registra: não muda nada no app nem nos dados dos clientes.
// Tentativas de senha errada usam os registros do Supabase e precisam da chave
// SUPABASE_MGMT_TOKEN (somente leitura). Sem ela, o item aparece "sem dados".
const URL_ = Deno.env.get('SUPABASE_URL')!;
const KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const RESEND = Deno.env.get('RESEND_API_KEY') ?? '';
const MGMT = Deno.env.get('SUPABASE_MGMT_TOKEN') ?? '';
const ALERT_TO = Deno.env.get('HEALTH_ALERT_TO') ?? 'daniel@leguno.com.br';
const SITE = 'https://app.leguno.com.br/';
const REF = 'yjpxjzgvshaabjpdpbsc';
const FROM = 'Léguno <nao-responda@leguno.com.br>';
const DB_LIMIT = 500 * 1024 * 1024; // plano gratuito do Supabase

type Status = 'ok' | 'atencao' | 'critico' | 'sem_dados';
type Check = { key: string; status: Status; value?: number | null; detail: string };

const admin = { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' };
const rest = (path: string, init: RequestInit = {}) =>
  fetch(`${URL_}/rest/v1/${path}`, { ...init, headers: { ...admin, ...(init.headers ?? {}) } });

export const NAMES: Record<string, string> = {
  site: 'Site no ar',
  banco: 'Banco de dados',
  rotinas: 'Rotinas automáticas',
  erros_app: 'Erros no app',
  limite_banco: 'Espaço do banco',
  senhas_erradas: 'Tentativas de senha errada',
  administradores: 'Administradores',
  protecao_tabelas: 'Proteção das tabelas',
};

async function timed<T>(fn: () => Promise<T>): Promise<{ ms: number; value?: T; error?: string }> {
  const t0 = performance.now();
  try {
    const value = await fn();
    return { ms: Math.round(performance.now() - t0), value };
  } catch (e) {
    return { ms: Math.round(performance.now() - t0), error: String(e).slice(0, 200) };
  }
}

async function checkSite(): Promise<Check> {
  const r = await timed(() => fetch(SITE, { signal: AbortSignal.timeout(10000) }));
  if (r.error || !r.value?.ok) {
    return { key: 'site', status: 'critico', value: r.ms, detail: r.error ? 'Não respondeu' : `Respondeu com erro ${r.value?.status}` };
  }
  await r.value.body?.cancel();
  return { key: 'site', status: r.ms > 3000 ? 'atencao' : 'ok', value: r.ms, detail: `Abriu em ${(r.ms / 1000).toFixed(1)} s` };
}

async function checkBanco(): Promise<Check> {
  const r = await timed(async () => {
    const x = await rest('cf_health_checks?select=id&limit=1');
    if (!x.ok) throw new Error(`erro ${x.status}`);
    await x.body?.cancel();
  });
  if (r.error) return { key: 'banco', status: 'critico', value: r.ms, detail: 'Não respondeu' };
  return { key: 'banco', status: r.ms > 1500 ? 'atencao' : 'ok', value: r.ms, detail: `Respondeu em ${r.ms} ms` };
}

async function internal(): Promise<Record<string, unknown> | null> {
  const r = await rest('rpc/cf_health_internal', { method: 'POST', body: '{}' });
  return r.ok ? await r.json() : null;
}

function fromInternal(d: Record<string, unknown> | null): Check[] {
  if (!d) {
    return [{ key: 'rotinas', status: 'sem_dados', detail: 'Não foi possível ler os dados internos' }];
  }
  const n = (k: string) => Number(d[k] ?? 0);
  const out: Check[] = [];

  // Rotinas automáticas: tarefas agendadas, chamadas às funções, Apple e WhatsApp.
  const rotinaFalhas = n('cron_failed_24h') + n('http_errors_1h') + n('apple_errors_24h') + n('whatsapp_failed_24h');
  const parts = [
    n('cron_failed_24h') ? `${n('cron_failed_24h')} tarefa(s) agendada(s) falharam em 24 h` : '',
    n('http_errors_1h') ? `${n('http_errors_1h')} chamada(s) com erro na última hora` : '',
    n('apple_errors_24h') ? `${n('apple_errors_24h')} aviso(s) da Apple com erro` : '',
    n('whatsapp_failed_24h') ? `${n('whatsapp_failed_24h')} mensagem(ns) de WhatsApp falharam` : '',
  ].filter(Boolean);
  const lastRun = d['cron_last_run'] ? Date.parse(String(d['cron_last_run'])) : 0;
  const stale = !lastRun || Date.now() - lastRun > 2 * 3600 * 1000;
  out.push({
    key: 'rotinas',
    status: stale ? 'critico' : rotinaFalhas >= 5 ? 'critico' : rotinaFalhas > 0 ? 'atencao' : 'ok',
    value: rotinaFalhas,
    detail: stale ? 'As tarefas agendadas pararam de rodar' : parts.length ? parts.join('; ') : 'Tudo rodando no horário',
  });

  // Erros do app.
  const e1 = n('app_errors_1h'), p1 = n('app_errors_people_1h'), e24 = n('app_errors_24h');
  out.push({
    key: 'erros_app',
    status: p1 >= 5 ? 'critico' : e1 >= 10 || p1 >= 2 ? 'atencao' : 'ok',
    value: e1,
    detail: `${e1} erro(s) na última hora (${p1} pessoa(s)); ${e24} em 24 h`,
  });

  // Espaço do banco.
  const pct = Math.round((n('db_bytes') / DB_LIMIT) * 100);
  out.push({
    key: 'limite_banco',
    status: pct >= 90 ? 'critico' : pct >= 70 ? 'atencao' : 'ok',
    value: pct,
    detail: `${pct}% do limite gratuito (${Math.round(n('db_bytes') / 1048576)} MB de 500 MB)`,
  });

  // Administrador novo = sinal de possível invasão.
  const novos = n('admins_new_24h');
  out.push({
    key: 'administradores',
    status: novos > 0 ? 'critico' : 'ok',
    value: n('admins_total'),
    detail: novos > 0
      ? `${novos} administrador(es) novo(s) nas últimas 24 h. Se não foi você, avise imediatamente.`
      : `${n('admins_total')} administrador(es), nenhum novo`,
  });

  // Tabela sem proteção (RLS) = dados expostos.
  const semRls = (d['tables_without_rls'] as string[] | undefined) ?? [];
  out.push({
    key: 'protecao_tabelas',
    status: semRls.length ? 'critico' : 'ok',
    value: semRls.length,
    detail: semRls.length ? `Sem proteção: ${semRls.join(', ')}` : 'Todas as tabelas protegidas',
  });
  return out;
}

/** Senhas erradas na última hora, pelos registros de acesso do Supabase. */
async function checkSenhas(): Promise<Check> {
  if (!MGMT) return { key: 'senhas_erradas', status: 'sem_dados', detail: 'Aguardando a chave de leitura do Supabase' };
  const end = new Date();
  const start = new Date(end.getTime() - 3600 * 1000);
  const sql = `select count(*) as n from edge_logs cross join unnest(metadata) as m cross join unnest(m.request) as req
    cross join unnest(m.response) as res where req.path like '%/auth/v1/token%' and res.status_code = 400`;
  const url = `https://api.supabase.com/v1/projects/${REF}/analytics/endpoints/logs.all?` +
    new URLSearchParams({ sql, iso_timestamp_start: start.toISOString(), iso_timestamp_end: end.toISOString() });
  try {
    const r = await fetch(url, { headers: { Authorization: `Bearer ${MGMT}` }, signal: AbortSignal.timeout(15000) });
    const body = await r.json().catch(() => ({}));
    if (!r.ok || body?.error) return { key: 'senhas_erradas', status: 'sem_dados', detail: 'Não foi possível ler os registros de acesso' };
    const n = Number(body?.result?.[0]?.n ?? 0);
    return {
      key: 'senhas_erradas',
      status: n >= 100 ? 'critico' : n >= 30 ? 'atencao' : 'ok',
      value: n,
      detail: `${n} tentativa(s) de senha errada na última hora`,
    };
  } catch {
    return { key: 'senhas_erradas', status: 'sem_dados', detail: 'Não foi possível ler os registros de acesso' };
  }
}

async function alertIfNeeded(checks: Check[]) {
  const r = await rest('cf_health_alerts?select=*');
  const prev: Array<{ check_key: string; last_status: string; last_sent_at: string | null }> = r.ok ? await r.json() : [];
  const byKey = new Map(prev.map((x) => [x.check_key, x]));
  const toSend: Check[] = [];
  for (const c of checks) {
    const p = byKey.get(c.key);
    const sentRecently = p?.last_sent_at && Date.now() - Date.parse(p.last_sent_at) < 6 * 3600 * 1000;
    const send = c.status === 'critico' && !(p?.last_status === 'critico' && sentRecently);
    if (send) toSend.push(c);
    if (!p || p.last_status !== c.status || send) {
      await rest('cf_health_alerts?on_conflict=check_key', {
        method: 'POST',
        headers: { Prefer: 'resolution=merge-duplicates' },
        body: JSON.stringify({
          check_key: c.key,
          last_status: c.status,
          last_sent_at: send ? new Date().toISOString() : p?.last_sent_at ?? null,
        }),
      });
    }
  }
  if (!toSend.length || !RESEND) return 0;
  const lines = toSend.map((c) => `• ${NAMES[c.key] ?? c.key}: ${c.detail}`);
  const text = `Atenção: o Léguno encontrou problema(s) agora.\n\n${lines.join('\n')}\n\n` +
    `Veja os detalhes no painel do administrador, aba Saúde e Segurança:\nhttps://app.leguno.com.br/`;
  const html = `<p><strong>Atenção: o Léguno encontrou problema(s) agora.</strong></p><ul>${
    toSend.map((c) => `<li><strong>${NAMES[c.key] ?? c.key}:</strong> ${c.detail}</li>`).join('')
  }</ul><p>Veja os detalhes no painel do administrador, aba <em>Saúde e Segurança</em>.</p>`;
  await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${RESEND}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ from: FROM, to: [ALERT_TO], subject: `Léguno: alerta (${toSend.map((c) => NAMES[c.key]).join(', ')})`, html, text }),
  }).catch(() => {});
  return toSend.length;
}

Deno.serve(async () => {
  // Não roda duas vezes em menos de 4 minutos (protege contra chamadas repetidas).
  const last = await rest('cf_health_checks?select=at&order=at.desc&limit=1');
  const lastRows: Array<{ at: string }> = last.ok ? await last.json() : [];
  if (lastRows[0] && Date.now() - Date.parse(lastRows[0].at) < 4 * 60 * 1000) {
    return new Response(JSON.stringify({ skipped: 'rodou há pouco' }), { headers: { 'Content-Type': 'application/json' } });
  }

  const [site, banco, dados, senhas] = await Promise.all([checkSite(), checkBanco(), internal(), checkSenhas()]);
  const checks = [site, banco, ...fromInternal(dados), senhas];
  const now = new Date().toISOString();
  await rest('cf_health_checks', {
    method: 'POST',
    body: JSON.stringify(checks.map((c) => ({ at: now, check_key: c.key, status: c.status, value: c.value ?? null, detail: c.detail }))),
  });
  // Guarda 30 dias de histórico.
  await rest(`cf_health_checks?at=lt.${new Date(Date.now() - 30 * 86400000).toISOString()}`, { method: 'DELETE' });
  await rest(`cf_app_errors?at=lt.${new Date(Date.now() - 90 * 86400000).toISOString()}`, { method: 'DELETE' });
  const alerts = await alertIfNeeded(checks);
  const worst = checks.some((c) => c.status === 'critico') ? 'critico' : checks.some((c) => c.status === 'atencao') ? 'atencao' : 'ok';
  return new Response(JSON.stringify({ worst, alerts, checks }), { headers: { 'Content-Type': 'application/json' } });
});
