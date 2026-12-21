// War Room do Léguno: roda a cada 5 minutos.
// - Todo dia às 8h: UM e-mail com o resumo completo do dia anterior
//   (contas novas, planos e pagamentos, visitas, instalações, erros e alertas).
// - Fora disso, só avisa na hora se algo sair do ar (e quando voltar ao normal)
//   ou se alguém se cadastrou e, depois de 30 minutos, ainda não conseguiu entrar no app,
//   ou se o Asaas (pagamentos) for barrado ou der erro ao gravar um aviso (no máximo 1 e-mail por hora).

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

async function userOf(id: string): Promise<{ email: string; confirmed: boolean }> {
  const r = await fetch(`${URL_}/auth/v1/admin/users/${id}`, { headers: H });
  if (!r.ok) return { email: 'e-mail não encontrado', confirmed: false };
  const u = await r.json();
  return { email: u?.email ?? 'sem e-mail', confirmed: !!u?.email_confirmed_at };
}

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

// Junta tudo o que aconteceu entre `from` e `to` (contas, pagamentos, instalações, visitas, erros).
async function collect(from: string, to: string): Promise<Section[]> {
  const f = encodeURIComponent(from), t = encodeURIComponent(to);
  const sections: Section[] = [];

  const subs = await get<{ owner_id: string; plan: string; status: string; created_at: string; internal: boolean | null }>(
    `cf_subscriptions?created_at=gte.${f}&created_at=lt.${t}&select=owner_id,plan,status,created_at,internal&order=created_at`);
  if (subs.length) {
    const lines: string[] = [];
    for (const s of subs) {
      lines.push(`${hhmm(s.created_at)} · <b>${esc(await emailOf(s.owner_id))}</b> · plano ${esc(s.plan)} (${esc(s.status)})${s.internal ? ' · conta interna' : ''}`);
    }
    sections.push({ title: `Contas novas (${subs.length})`, lines, urgent: false });
  }

  const hist = await get<{ owner_id: string; changed_at: string; source: string; old_row: Record<string, unknown> | null; new_row: Record<string, unknown> | null }>(
    `cf_subscription_history?changed_at=gte.${f}&changed_at=lt.${t}&select=owner_id,changed_at,source,old_row,new_row&order=changed_at`);
  const changes = hist.filter((h) => h.old_row && h.new_row &&
    (h.old_row.plan !== h.new_row.plan || h.old_row.status !== h.new_row.status));
  if (changes.length) {
    const lines: string[] = [];
    for (const h of changes) {
      lines.push(`${hhmm(h.changed_at)} · <b>${esc(await emailOf(h.owner_id))}</b>: ${esc(h.old_row!.plan)}/${esc(h.old_row!.status)} → <b>${esc(h.new_row!.plan)}/${esc(h.new_row!.status)}</b> (origem: ${esc(h.source)})`);
    }
    sections.push({ title: `Planos e pagamentos que mudaram (${changes.length})`, lines, urgent: false });
  }

  const visits = await get<{ at: string; kind: string; platform: string | null; referrer: string | null }>(
    `cf_warroom_visits?at=gte.${f}&at=lt.${t}&select=at,kind,platform,referrer&order=at`);
  const installs = visits.filter((v) => v.kind === 'instalacao');
  const site = visits.filter((v) => v.kind === 'visita_site');
  const app = visits.filter((v) => v.kind === 'visita_app');
  const count = (list: typeof visits, key: (v: typeof visits[number]) => string) => {
    const m = new Map<string, number>();
    for (const v of list) { const k = key(v); m.set(k, (m.get(k) ?? 0) + 1); }
    return [...m].sort((x, y) => y[1] - x[1]).map(([k, n]) => `${esc(k)} (${n})`).join(', ');
  };
  const vl: string[] = [];
  vl.push(`Visitas ao site: <b>${site.length}</b>${site.length ? ' · de onde vieram: ' + count(site, (v) => v.referrer || 'acesso direto') : ''}`);
  vl.push(`Acessos ao app: <b>${app.length}</b>${app.length ? ' · ' + count(app, (v) => plat(v.platform)) : ''}`);
  vl.push(`Instalações (primeira abertura no celular): <b>${installs.length}</b>${installs.length ? ' · ' + count(installs, (v) => plat(v.platform)) : ''}`);
  sections.push({ title: 'Visitas e instalações', lines: vl, urgent: false });

  const errs = await get<{ platform: string | null; screen: string | null; message: string; fingerprint: string }>(
    `cf_app_errors?at=gte.${f}&at=lt.${t}&select=platform,screen,message,fingerprint&order=at`);
  if (errs.length) {
    const by = new Map<string, { n: number; e: typeof errs[number] }>();
    for (const e of errs) { const g = by.get(e.fingerprint); if (g) g.n++; else by.set(e.fingerprint, { n: 1, e }); }
    sections.push({
      title: `Erros no app (${errs.length})`,
      lines: [...by.values()].sort((x, y) => y.n - x.n).slice(0, 10).map(({ n, e }) =>
        `${n}× · ${esc(plat(e.platform))} · tela ${esc(e.screen || '?')}: ${esc(e.message.slice(0, 140))}`),
      urgent: false,
    });
  }

  const hc = await get<{ check_key: string; status: string }>(
    `cf_health_checks?at=gte.${f}&at=lt.${t}&status=in.(critico,atencao)&select=check_key,status`);
  if (hc.length) {
    const m = new Map<string, { c: number; a: number }>();
    for (const h of hc) { const g = m.get(h.check_key) ?? { c: 0, a: 0 }; if (h.status === 'critico') g.c++; else g.a++; m.set(h.check_key, g); }
    sections.push({
      title: 'Alertas do sistema',
      lines: [...m].map(([k, g]) => `${esc(CHECK[k] ?? k)}: ${g.c ? `<b>${g.c} verificação(ões) com problema</b>` : ''}${g.c && g.a ? ' · ' : ''}${g.a ? `${g.a} com atenção` : ''}`),
      urgent: hc.some((h) => h.status === 'critico'),
    });
  }
  return sections;
}

Deno.serve(async () => {
  const now = new Date();

  // Durante o dia, só avisa na hora se algo sair do ar (e quando voltar).
  const checks = await get<{ check_key: string; status: string; detail: string | null; at: string }>(
    `cf_health_checks?at=gt.${encodeURIComponent(new Date(now.getTime() - 15 * 60_000).toISOString())}&select=check_key,status,detail,at&order=at.desc`);
  const latest = new Map<string, { status: string; detail: string | null }>();
  for (const c of checks) if (!latest.has(c.check_key)) latest.set(c.check_key, c);
  const prev = (await state<Record<string, string>>('checks')) ?? {};
  const next: Record<string, string> = { ...prev };
  const probLines: string[] = [];
  for (const [k, c] of latest) {
    const was = prev[k];
    if (c.status === 'sem_dados') continue;
    // "atenção" não gera e-mail na hora: entra no resumo das 8h.
    const now_ = c.status === 'critico' ? 'critico' : 'ok';
    next[k] = now_;
    if (was === now_) continue;
    if (now_ === 'critico') {
      probLines.push(`<b>${esc(CHECK[k] ?? k)}</b>: FORA DO AR / COM PROBLEMA${c.detail ? ' · ' + esc(c.detail) : ''}`);
    } else if (was === 'critico') {
      probLines.push(`${esc(CHECK[k] ?? k)}: voltou ao normal`);
    }
  }
  if (!checks.length && prev.__vigia !== 'parado') {
    probLines.push('<b>A verificação automática de saúde não rodou nos últimos 15 minutos.</b>');
    next.__vigia = 'parado';
  } else if (checks.length) {
    if (prev.__vigia === 'parado') probLines.push('A verificação automática de saúde voltou a rodar.');
    next.__vigia = 'ok';
  }

  const dayStart = new Date(Date.UTC(brt(now).getUTCFullYear(), brt(now).getUTCMonth(), brt(now).getUTCDate(), 3)).toISOString();
  const today = await mailsSince(dayStart);
  let sent = false;
  if (probLines.length && today.length < DAILY_LIMIT) {
    sent = await send('EMERGÊNCIA · Problema no sistema', [{ title: 'Problema no sistema', lines: probLines, urgent: true }], true);
  }
  if (sent || !probLines.length) await setState('checks', next);

  // Cadastro que não chegou a entrar no app (sem perfil criado) depois de 30 minutos: avisa uma vez.
  const t30 = encodeURIComponent(new Date(now.getTime() - 30 * 60_000).toISOString());
  const t3d = encodeURIComponent(new Date(now.getTime() - 3 * 24 * 3600_000).toISOString());
  const fresh = await get<{ owner_id: string; created_at: string }>(
    `cf_subscriptions?created_at=lt.${t30}&created_at=gt.${t3d}&internal=is.false&select=owner_id,created_at&order=created_at`);
  const alerted = (await state<string[]>('stuck')) ?? [];
  const stuckIds: string[] = [];
  const stuckLines: string[] = [];
  for (const f of fresh) {
    if (alerted.includes(f.owner_id)) continue;
    const prof = await get<{ owner_id: string }>(`cf_profiles?owner_id=eq.${f.owner_id}&select=owner_id`);
    if (prof.length) continue;
    const u = await userOf(f.owner_id);
    stuckIds.push(f.owner_id);
    stuckLines.push(`<b>${esc(u.email)}</b> · cadastrou às ${hhmm(f.created_at)} · ${u.confirmed
      ? 'confirmou o e-mail, mas ainda não entrou no app'
      : '<b>ainda não confirmou o e-mail</b> (pode ter ido para o spam)'}`);
  }
  if (stuckLines.length && (await mailsSince(dayStart)).length < DAILY_LIMIT) {
    stuckLines.push('Sugestão: mande para a pessoa entrar em <b>app.leguno.com.br</b> (ou no app do celular), tocar em <b>Entrar</b> e usar o e-mail e a senha do cadastro. Se esqueceu a senha, tocar em <b>Esqueci minha senha</b>.');
    const ok = await send('ATENÇÃO · Cadastro sem conseguir entrar', [{ title: 'Pessoas que se cadastraram e ainda não entraram', lines: stuckLines, urgent: true }], true);
    if (ok) await setState('stuck', [...alerted, ...stuckIds].slice(-300));
  }

  // Asaas barrado: o aviso de pagamento foi recusado (401) ou deu erro ao gravar (500).
  // Só conta quando chegou um aviso de verdade (com nome de evento) ou erro nosso; avisa no máximo 1 vez por hora.
  const aCur = (await state<{ at: string }>('asaas'))?.at ?? new Date(now.getTime() - 10 * 60_000).toISOString();
  const fal = await get<{ at: string; status: number; motivo: string; evento: string | null }>(
    `cf_warroom_asaas_falhas?at=gt.${encodeURIComponent(aCur)}&select=at,status,motivo,evento&order=at`);
  const reais = fal.filter((x) => x.evento || x.status >= 500);
  if (!reais.length) {
    if (fal.length) await setState('asaas', { at: now.toISOString() });
  } else {
    const lastA = (await state<{ at: string }>('asaas_mail'))?.at;
    const okHora = !lastA || now.getTime() - new Date(lastA).getTime() >= 3600_000;
    if (okHora && (await mailsSince(dayStart)).length < DAILY_LIMIT) {
      const by = new Map<string, number>();
      for (const x of reais) {
        const k = `${x.status} · ${x.motivo}${x.evento ? ' · aviso: ' + x.evento : ''}`;
        by.set(k, (by.get(k) ?? 0) + 1);
      }
      const lines = [...by].map(([k, n]) => `${n}× ${esc(k)}`);
      lines.push(`Primeira tentativa às ${hhmm(reais[0].at)}, última às ${hhmm(reais[reais.length - 1].at)}.`);
      lines.push('O Asaas tenta de novo sozinho. Confira em <b>Asaas › Integrações › Webhooks › Logs de Webhooks</b>. Se o código secreto mudou, ele precisa ser o mesmo nos dois lados: <b>ASAAS_WEBHOOK_TOKEN</b> no Supabase e o <b>Token de autenticação</b> no Asaas.');
      const ok = await send('EMERGÊNCIA · Asaas barrado', [{ title: 'Avisos de pagamento do Asaas recusados', lines, urgent: true }], true);
      if (ok) {
        await setState('asaas', { at: now.toISOString() });
        await setState('asaas_mail', { at: now.toISOString() });
      }
    }
  }

  // Resumo do dia anterior às 8h (horário de Brasília): o único e-mail do dia.
  const hourBrt = brt(now).getUTCHours();
  const todayBrt = brt(now).toISOString().substring(0, 10);
  const lastDaily = (await state<{ day: string }>('daily'))?.day;
  if (hourBrt >= 8 && lastDaily !== todayBrt) {
    const y0 = new Date(Date.parse(dayStart) - 24 * 3600_000).toISOString();
    const sections = await collect(y0, dayStart);
    const paying = await get<{ owner_id: string }>(`cf_subscriptions?status=eq.active&internal=is.false&select=owner_id`);
    const trials = await get<{ owner_id: string }>(`cf_subscriptions?status=eq.trialing&internal=is.false&select=owner_id`);
    sections.unshift({
      title: 'Situação hoje',
      lines: [`<b>${paying.length}</b> conta(s) pagante(s) e <b>${trials.length}</b> em teste grátis`],
      urgent: false,
    });
    const d = brt(new Date(y0)).toISOString();
    const ok = await send(`Resumo de ontem (${d.substring(8, 10)}/${d.substring(5, 7)})`, sections, false);
    if (ok) {
      await setState('daily', { day: todayBrt });
      await fetch(`${URL_}/rest/v1/rpc/cf_warroom_cleanup`, { method: 'POST', headers: H, body: '{}' });
    }
  }

  return Response.json({ sent, emergency: probLines.length > 0 });
});
