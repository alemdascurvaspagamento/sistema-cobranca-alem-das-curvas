// Mensagens automáticas do Léguno pelo WhatsApp oficial (Meta).
//
// Chamada a cada hora cheia (pg_cron). Para cada profissional que LIGOU as
// mensagens, manda a confirmação da véspera e os lembretes de cobrança no
// horário escolhido. Cada mensagem é registrada antes de sair, então chamar
// de novo nunca repete.
//
// Travas de segurança:
// - Fora do modo "live" (WHATSAPP_MODE), só contas de teste (cf_beta_testers
//   com 'whatsapp') entram, e só os números de WHATSAPP_TEST_TO recebem.
// - Agenda Grátis não envia (só quem está no teste, em dia ou cortesia).
//
// Com o login da pessoa:
//   {"preview": true}  → lista o que sairia hoje/amanhã, sem mandar nada.
//   {"test": true}     → manda uma confirmação de exemplo para o WhatsApp da pessoa.
import { Outgoing, Settings, normalizePhone, plan, samePhone } from './plan.ts';

const URL_ = Deno.env.get('SUPABASE_URL')!;
const KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const WA_TOKEN = Deno.env.get('WHATSAPP_TOKEN') ?? '';
const WA_PHONE_ID = Deno.env.get('WHATSAPP_PHONE_ID') ?? '';
const LIVE = (Deno.env.get('WHATSAPP_MODE') ?? '') === 'live';
const TEST_TO = (Deno.env.get('WHATSAPP_TEST_TO') ?? '')
  .split(',').map((x) => normalizePhone(x)).filter((x): x is string => !!x);
const GRAPH = 'https://graph.facebook.com/v21.0';

const admin = { apikey: KEY, Authorization: `Bearer ${KEY}` };
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

function nowSaoPaulo(): { date: string; hour: number } {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Sao_Paulo', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23',
  }).formatToParts(new Date());
  const get = (t: string) => parts.find((p) => p.type === t)!.value;
  return { date: `${get('year')}-${get('month')}-${get('day')}`, hour: Number(get('hour')) };
}

async function rest(path: string, init: RequestInit = {}) {
  return await fetch(`${URL_}/rest/v1/${path}`, {
    ...init,
    headers: { ...admin, 'Content-Type': 'application/json', ...(init.headers ?? {}) },
  });
}

async function rpcBool(fn: string, args: Record<string, unknown>): Promise<boolean> {
  const r = await rest(`rpc/${fn}`, { method: 'POST', body: JSON.stringify(args) });
  return r.ok && (await r.json()) === true;
}

async function betaTesters(): Promise<Set<string>> {
  const r = await rest(`cf_beta_testers?features=cs.{whatsapp}&select=user_id`);
  const rows: Array<{ user_id: string }> = r.ok ? await r.json() : [];
  return new Set(rows.map((x) => x.user_id));
}

const allowed = (phone: string) => LIVE || TEST_TO.some((t) => samePhone(t, phone));

/** Manda um modelo aprovado. Devolve o id da mensagem na Meta ou o erro. */
async function sendTemplate(o: Pick<Outgoing, 'phone' | 'template' | 'params' | 'buttons' | 'link'>) {
  const components: unknown[] = [
    { type: 'body', parameters: o.params.map((text) => ({ type: 'text', text })) },
  ];
  if (o.buttons) {
    components.push(
      { type: 'button', sub_type: 'quick_reply', index: '0', parameters: [{ type: 'payload', payload: 'confirmo' }] },
      { type: 'button', sub_type: 'quick_reply', index: '1', parameters: [{ type: 'payload', payload: 'remarcar' }] },
    );
  }
  if (o.link) {
    // Botão "Pagar com Pix": o endereço fixo está no modelo, aqui vai só o código da página.
    components.push({ type: 'button', sub_type: 'url', index: '0', parameters: [{ type: 'text', text: o.link }] });
  }
  const r = await fetch(`${GRAPH}/${WA_PHONE_ID}/messages`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${WA_TOKEN}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      messaging_product: 'whatsapp',
      to: o.phone,
      type: 'template',
      template: { name: o.template, language: { code: 'pt_BR' }, components },
    }),
  });
  const body = await r.json().catch(() => ({}));
  if (!r.ok) return { id: null, error: String(body?.error?.message ?? r.status).slice(0, 300) };
  return { id: String(body?.messages?.[0]?.id ?? ''), error: null };
}

/** Registra e manda. Se já existe registro igual, não faz nada (nunca repete). */
async function deliver(owner: string, o: Outgoing): Promise<string> {
  const status = !o.phone ? 'sem_telefone' : allowed(o.phone) ? 'pendente' : 'bloqueada_teste';
  const ins = await rest('cf_whatsapp_messages?on_conflict=owner_id,kind,ref_key', {
    method: 'POST',
    headers: { Prefer: 'resolution=ignore-duplicates,return=representation' },
    body: JSON.stringify({
      owner_id: owner, client_id: o.clientId || null, client_name: o.clientName, kind: o.kind,
      ref_key: o.refKey, ref_date: o.refDate, to_phone: o.phone || null, status,
    }),
  });
  const rows: Array<{ id: string }> = ins.ok ? await ins.json() : [];
  if (!rows.length) return 'repetida';
  if (status !== 'pendente') return status;
  const res = await sendTemplate(o);
  await rest(`cf_whatsapp_messages?id=eq.${rows[0].id}`, {
    method: 'PATCH',
    body: JSON.stringify({
      status: res.id ? 'enviada' : 'falhou', wa_message_id: res.id, error: res.error,
      updated_at: new Date().toISOString(),
    }),
  });
  return res.id ? 'enviada' : 'falhou';
}

async function userFrom(req: Request): Promise<{ id: string } | null> {
  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const u = await fetch(`${URL_}/auth/v1/user`, { headers: { apikey: KEY, Authorization: `Bearer ${token}` } });
  return u.ok ? await u.json() : null;
}

async function settingsOf(owner: string): Promise<Settings & { my_phone: string | null } | null> {
  const r = await rest(`cf_whatsapp_settings?owner_id=eq.${owner}&select=*`);
  const rows = r.ok ? await r.json() : [];
  return rows[0] ?? null;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  const { date, hour } = nowSaoPaulo();
  const body = await req.json().catch(() => ({}));

  // Pedidos feitos de dentro do app, com o login da pessoa.
  if (body?.preview || body?.test) {
    const user = await userFrom(req);
    if (!user) return json({ error: 'Entre na sua conta.' }, 401);
    const s = await settingsOf(user.id);
    if (!s) return json({ error: 'Ligue as mensagens automáticas primeiro.' }, 404);

    if (body.preview) {
      const list = plan(s, date, hour, true).map((o) => ({
        kind: o.kind, client: o.clientName, date: o.refDate, phone: o.phone ? `•••${o.phone.slice(-4)}` : '',
        ok: !!o.phone,
      }));
      return json({ date, items: list });
    }

    // Teste: confirmação de exemplo para o WhatsApp do próprio profissional.
    if (!WA_TOKEN || !WA_PHONE_ID) return json({ error: 'O WhatsApp do Léguno ainda não está ligado.' }, 503);
    const phone = normalizePhone(s.my_phone);
    if (!phone) return json({ error: 'Informe o seu WhatsApp com DDD.' }, 400);
    if (!allowed(phone)) return json({ error: 'Durante os testes, só números autorizados recebem mensagens.' }, 403);
    const pro = (s.payload?.pro ?? '').trim() || 'Léguno';
    const res = await sendTemplate({
      phone, template: 'leguno_confirmacao_aula', buttons: true,
      params: ['Ana', 'terça-feira, 01/12', '07:00', pro],
    });
    if (res.id) {
      await rest('cf_whatsapp_messages', {
        method: 'POST',
        body: JSON.stringify({
          owner_id: user.id, kind: 'teste', ref_key: `teste|${Date.now()}`, to_phone: phone,
          client_name: 'Teste', status: 'enviada', wa_message_id: res.id,
        }),
      });
      return json({ sent: 1 });
    }
    return json({ error: `A Meta recusou: ${res.error}` }, 502);
  }

  // Envio do horário (pg_cron).
  if (!WA_TOKEN || !WA_PHONE_ID) return json({ skipped: 'sem credenciais do WhatsApp' });
  const r = await rest('cf_whatsapp_settings?enabled=eq.true&select=*&limit=1000');
  const all: Settings[] = r.ok ? await r.json() : [];
  const beta = LIVE ? null : await betaTesters();
  const tally: Record<string, number> = {};
  for (const s of all) {
    if (beta && !beta.has(s.owner_id)) continue;
    const out = plan(s, date, hour);
    if (!out.length) continue;
    if (!(await rpcBool('_cf_has_plan', { p_owner: s.owner_id }))) continue;
    for (const o of out) {
      const st = await deliver(s.owner_id, o);
      tally[st] = (tally[st] ?? 0) + 1;
    }
  }
  return json({ date, hour, live: LIVE, owners: all.length, ...tally });
});
