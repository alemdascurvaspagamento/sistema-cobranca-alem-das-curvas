// War Room do Léguno: roda a cada 5 minutos e avisa o Daniel por e-mail.
// - Na hora: conta nova, mudança de plano/pagamento, instalação do app, erro no app, problema no sistema.
// - Visitas ao site e ao app: juntas, no máximo 1 e-mail por hora (das 7h às 23h).
// - Todo dia às 8h: resumo do dia anterior.
// Limite: até 40 e-mails do War Room por dia (o resto espera o próximo envio).
const URL_ = Deno.env.get('SUPABASE_URL')!;
const KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const RESEND = Deno.env.get('RESEND_API_KEY') ?? '';
const TO = Deno.env.get('WARROOM_TO') ?? 'daniel@leguno.com.br';
const FROM = 'Léguno War Room <nao-responda@leguno.com.br>';
const DAILY_LIMIT = 40;

const H = { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' };
async function get<T>(path: string): Promise<T[]> {
  const r = await fetch(`${URL_}/rest/v1/${path}`, { headers: H });
  return r.ok ? await r.json() : [];
}
async function post(path: string, body: unknown, prefer = 'resolution=merge-duplicates') {
  await fetch(`${URL_}/rest/v1/${path}`, { method: 'POST', headers: { ...H, Prefer: prefer }, body: JSON.stringify(body) });
}
async function state<T>(key: string): Promise<T | null> {
  const rows = await get<{ value: T }>(`cf_warroom_state?key=eq.${key}&select=value`);
  return rows[0]?.value ?? null;
}
const setState = (key: string, value: unknown) =>
  post('cf_warroom_state', { key, value, updated_at: new Date().toISOString() });

async function emailOf(id: string): Promise<string> {
  const r = await fetch(`${URL_}/auth/v1/admin/users/${id}`, { headers: H });
  if (!r.ok) return 'e-mail não encontrado';
  const u = await r.json();
  return u?.email ?? 'sem e-mail';
}

const brt = (d: Date) => new Date(d.getTime() - 3 * 3600_000);
const hhmm = (iso: string) => brt(new Date(iso)).toISOString().substring(11, 16);
const esc = (s: unknown) => String(s ?? '').replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]!));
const PLAT: Record<string, string> = { web: 'navegador', android: 'Android', iOS: 'iPhone', ios: 'iPhone', macOS: 'Mac' };
const plat = (p?: string | null) => PLAT[p ?? ''] ?? (p || 'navegador');
const CHECK: Record<string, string> = {
  site: 'Site no ar', banco: 'Banco de dados', rotinas: 'Rotinas automáticas', erros_app: 'Erros no app',
  limite_banco: 'Espaço do banco', administradores: 'Administradores', protecao_tabelas: 'Proteção das tabelas',
  senhas_erradas: 'Tentativas de senha errada',
};

type Section = { title: string; lines: string[]; urgent: boolean };

async function mailsSince(iso: string) {
  return await get<{ id: number; at: string }>(`cf_warroom_mails?at=gte.${encodeURIComponent(iso)}&select=id,at&order=at.desc`);
}

async function send(subject: string, sections: Section[], urgent: boolean): Promise<boolean> {
  if (!RESEND) return false;
  const html = `<div style="font-family:Arial,sans-serif;max-width:560px;color:#0F2236">
<div style="background:#0F2236;color:#fff;padding:14px 18px;border-radius:10px">
<b style="font-size:18px">Léguno · War Room</b><br><span style="color:#C9D6E2;font-size:13px">${esc(subject)}</span></div>
${sections.map((s) => `<h3 style="margin:18px 0 6px;color:${s.urgent ? '#B42330' : '#0A7E8C'}">${esc(s.title)}</h3>
<ul style="margin:0;padding-left:18px;line-height:1.5">${s.lines.map((l) => `<li>${l}</li>`).join('')}</ul>`).join('')}
<p style="color:#55657A;font-size:12px;margin-top:22px">Avisos automáticos do Léguno. Horários de Brasília.</p></div>`;
  const text = sections.map((s) => `${s.title}\n${s.lines.map((l) => '- ' + l.replace(/<[^>]+>/g, '')).join('\n')}`).join('\n\n');
  const r = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${RESEND}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ from: FROM, to: [TO], subject: `War Room · ${subject}`, html, text }),
  });
  if (r.ok) await post('cf_warroom_mails', { subject, urgent }, 'return=minimal');
  return r.ok;
}

Deno.serve(async () => {
  const now = new Date();
  const nowIso = now.toISOString();
  const cursor = (await state<{ at: string }>('cursor'))?.at ?? new Date(now.getTime() - 10 * 60_000).toISOString();
  const since = encodeURIComponent(cursor);
  const sections: Section[] = [];
  let urgent = false;

  // 1) Contas novas
  const subs = await get<{ owner_id: string; plan: string; status: string; created_at: string; internal: boolean | null }>(
    `cf_subscriptions?created_at=gt.${since}&created_at=lte.${encodeURIComponent(nowIso)}&select=owner_id,plan,status,created_at,internal&order=created_at`);
  if (subs.length) {
    const lines: string[] = [];
    for (const s of subs) {
      lines.push(`${hhmm(s.created_at)} · <b>${esc(await emailOf(s.owner_id))}</b> · plano ${esc(s.plan)} (${esc(s.status)})${s.internal ? ' · conta interna' : ''}`);
    }
    sections.push({ title: `Conta nova no Léguno (${subs.length})`, lines, urgent: true });
    urgent = true;
  }

  // 2) Mudanças de plano, assinatura e pagamento
  const hist = await get<{ owner_id: string; changed_at: string; source: string; old_row: Record<string, unknown> | null; new_row: Record<string, unknown> | null }>(
    `cf_subscription_history?changed_at=gt.${since}&changed_at=lte.${encodeURIComponent(nowIso)}&select=owner_id,changed_at,source,old_row,new_row&order=changed_at`);
  const changes = hist.filter((h) => h.old_row && h.new_row &&
    (h.old_row.plan !== h.new_row.plan || h.old_row.status !== h.new_row.status));
  if (changes.length) {
    const lines: string[] = [];
    for (const h of changes) {
      lines.push(`${hhmm(h.changed_at)} · <b>${esc(await emailOf(h.owner_id))}</b>: ${esc(h.old_row!.plan)}/${esc(h.old_row!.status)} → <b>${esc(h.new_row!.plan)}/${esc(h.new_row!.status)}</b> (origem: ${esc(h.source)})`);
    }
    sections.push({ title: `Plano ou pagamento mudou (${changes.length})`, lines, urgent: true });
    urgent = true;
  }

  // 3) Visitas e instalações
  const visits = await get<{ at: string; kind: string; platform: string | null; page: string | null; referrer: string | null }>(
    `cf_warroom_visits?at=gt.${since}&at=lte.${encodeURIComponent(nowIso)}&select=at,kind,platform,page,referrer&order=at`);
  const installs = visits.filter((v) => v.kind === 'instalacao');
  if (installs.length) {
    sections.push({
      title: `App instalado e aberto pela primeira vez (${installs.length})`,
      lines: installs.map((v) => `${hhmm(v.at)} · ${esc(plat(v.platform))}`),
      urgent: true,
    });
    urgent = true;
  }
  const site = visits.filter((v) => v.kind === 'visita_site');
  const app = visits.filter((v) => v.kind === 'visita_app');
  const visitLines: string[] = [];
  if (site.length) {
    const refs = new Map<string, number>();
    for (const v of site) { const r = v.referrer || 'acesso direto'; refs.set(r, (refs.get(r) ?? 0) + 1); }
    visitLines.push(`<b>${site.length}</b> visita(s) ao site leguno.com.br · de onde vieram: ${[...refs].map(([r, n]) => `${esc(r)} (${n})`).join(', ')}`);
  }
  if (app.length) {
    const plats = new Map<string, number>();
    for (const v of app) { const p = plat(v.platform); plats.set(p, (plats.get(p) ?? 0) + 1); }
    visitLines.push(`<b>${app.length}</b> acesso(s) ao app · ${[...plats].map(([p, n]) => `${esc(p)} (${n})`).join(', ')}`);
  }

  // 4) Erros no app
  const errs = await get<{ at: string; platform: string | null; screen: string | null; message: string; fingerprint: string }>(
    `cf_app_errors?at=gt.${since}&at=lte.${encodeURIComponent(nowIso)}&select=at,platform,screen,message,fingerprint&order=at`);
  if (errs.length) {
    const by = new Map<string, { n: number; e: typeof errs[number] }>();
    for (const e of errs) { const g = by.get(e.fingerprint); if (g) g.n++; else by.set(e.fingerprint, { n: 1, e }); }
    sections.push({
      title: `Erro no app (${errs.length})`,
      lines: [...by.values()].slice(0, 8).map(({ n, e }) =>
        `${n}× · ${esc(plat(e.platform))} · tela ${esc(e.screen || '?')}: ${esc(e.message.slice(0, 140))}`),
      urgent: true,
    });
    urgent = true;
  }

  // 5) Problemas do sistema (mudança de estado das verificações de saúde)
  const checks = await get<{ check_key: string; status: string; detail: string | null; at: string }>(
    `cf_health_checks?at=gt.${encodeURIComponent(new Date(now.getTime() - 15 * 60_000).toISOString())}&select=check_key,status,detail,at&order=at.desc`);
  const latest = new Map<string, { status: string; detail: string | null }>();
  for (const c of checks) if (!latest.has(c.check_key)) latest.set(c.check_key, c);
  const prev = (await state<Record<string, string>>('checks')) ?? {};
  const next: Record<string, string> = { ...prev };
  const probLines: string[] = [];
  for (const [k, c] of latest) {
    next[k] = c.status;
    const was = prev[k];
    if (was === c.status || c.status === 'sem_dados') continue;
    if (c.status === 'critico' || c.status === 'atencao') {
      probLines.push(`<b>${esc(CHECK[k] ?? k)}</b>: ${c.status === 'critico' ? 'PROBLEMA' : 'atenção'}${c.detail ? ' · ' + esc(c.detail) : ''}`);
    } else if (was === 'critico' || was === 'atencao') {
      probLines.push(`${esc(CHECK[k] ?? k)}: voltou ao normal`);
    }
  }
  // Sem verificação nos últimos 15 minutos = a própria vigilância parou.
  if (!checks.length && prev.__vigia !== 'parado') {
    probLines.push('<b>A verificação automática de saúde não rodou nos últimos 15 minutos.</b>');
    next.__vigia = 'parado';
  } else if (checks.length) next.__vigia = 'ok';
  if (probLines.length) {
    sections.unshift({ title: 'Problema no sistema', lines: probLines, urgent: true });
    urgent = true;
  }

  // Decide se envia agora
  const dayStart = new Date(Date.UTC(brt(now).getUTCFullYear(), brt(now).getUTCMonth(), brt(now).getUTCDate(), 3)).toISOString();
  const today = await mailsSince(dayStart);
  const hourBrt = brt(now).getUTCHours();
  const lastMail = today[0]?.at ? new Date(today[0].at).getTime() : 0;
  const visitsDue = visitLines.length > 0 && hourBrt >= 7 && hourBrt < 23 && now.getTime() - lastMail >= 60 * 60_000;
  if (visitLines.length) sections.push({ title: 'Visitas', lines: visitLines, urgent: false });

  let sent = false;
  const canSend = today.length < DAILY_LIMIT;
  if (sections.length && canSend && (urgent || visitsDue)) {
    const head = sections.filter((s) => s.urgent).map((s) => s.title.replace(/ \(\d+\)$/, '')).join(' · ') || 'Visitas';
    sent = await send(head, sections, urgent);
  }
  // Avança o marcador quando avisou, ou quando não havia nada para avisar.
  // Visitas que ainda esperam a hora certa continuam guardadas para o próximo e-mail.
  if (sent || (!urgent && !visitLines.length)) await setState('cursor', { at: nowIso });
  await setState('checks', next);

  // Resumo diário às 8h (horário de Brasília)
  const todayBrt = brt(now).toISOString().substring(0, 10);
  const lastDaily = (await state<{ day: string }>('daily'))?.day;
  if (hourBrt >= 8 && lastDaily !== todayBrt) {
    const y0 = new Date(Date.parse(dayStart) - 24 * 3600_000).toISOString();
    const y1 = dayStart;
    const range = `at=gte.${encodeURIComponent(y0)}&at=lt.${encodeURIComponent(y1)}`;
    const v = await get<{ kind: string }>(`cf_warroom_visits?${range}&select=kind`);
    const e = await get<{ id: number }>(`cf_app_errors?${range}&select=id`);
    const nAcc = await get<{ owner_id: string }>(`cf_subscriptions?created_at=gte.${encodeURIComponent(y0)}&created_at=lt.${encodeURIComponent(y1)}&select=owner_id`);
    const paying = await get<{ owner_id: string }>(`cf_subscriptions?status=eq.active&internal=is.false&select=owner_id`);
    const trials = await get<{ owner_id: string }>(`cf_subscriptions?status=eq.trialing&internal=is.false&select=owner_id`);
    const c = (k: string) => v.filter((x) => x.kind === k).length;
    const ok = await send(`Resumo de ontem (${brt(new Date(y0)).toISOString().substring(8, 10)}/${brt(new Date(y0)).toISOString().substring(5, 7)})`, [{
      title: 'Ontem no Léguno',
      lines: [
        `Visitas ao site: <b>${c('visita_site')}</b>`,
        `Acessos ao app: <b>${c('visita_app')}</b>`,
        `Instalações (primeira abertura no celular): <b>${c('instalacao')}</b>`,
        `Contas novas: <b>${nAcc.length}</b>`,
        `Erros no app: <b>${e.length}</b>`,
        `Hoje: <b>${paying.length}</b> conta(s) pagante(s) e <b>${trials.length}</b> em teste grátis`,
      ],
      urgent: false,
    }], false);
    if (ok) {
      await setState('daily', { day: todayBrt });
      await fetch(`${URL_}/rest/v1/rpc/cf_warroom_cleanup`, { method: 'POST', headers: H, body: '{}' });
    }
  }

  return Response.json({ sent, urgent, sections: sections.map((s) => s.title) });
});
