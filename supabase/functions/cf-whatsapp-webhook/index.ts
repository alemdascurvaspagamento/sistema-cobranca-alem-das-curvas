// Recebe da Meta as novidades do WhatsApp do Léguno:
// - situação de cada mensagem (entregue, lida, falhou);
// - respostas dos botões "Confirmo" / "Preciso remarcar";
// - qualquer outra mensagem que um cliente mande para o número do Léguno.
//
// GET: verificação do endereço (a Meta manda hub.verify_token = WHATSAPP_VERIFY_TOKEN).
// POST: confere a assinatura com WHATSAPP_APP_SECRET (se configurada) antes de ler.
const URL_ = Deno.env.get('SUPABASE_URL')!;
const KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const VERIFY = (Deno.env.get('WHATSAPP_VERIFY_TOKEN') ?? '').trim();
// A chave secreta da Meta tem 32 letras/números. Se vier colada junto com outro texto,
// usa só o trecho de 32 caracteres.
const RAW_SECRET = (Deno.env.get('WHATSAPP_APP_SECRET') ?? '').trim();
const APP_SECRET = RAW_SECRET.length === 32 ? RAW_SECRET : (RAW_SECRET.match(/[a-f0-9]{32}/i)?.[0] ?? RAW_SECRET);
const WA_TOKEN = Deno.env.get('WHATSAPP_TOKEN') ?? '';
const WA_PHONE_ID = Deno.env.get('WHATSAPP_PHONE_ID') ?? '';
const GRAPH = 'https://graph.facebook.com/v21.0';

const admin = { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' };

async function rest(path: string, init: RequestInit = {}) {
  return await fetch(`${URL_}/rest/v1/${path}`, { ...init, headers: { ...admin, ...(init.headers ?? {}) } });
}

async function validSignature(raw: string, header: string | null): Promise<boolean> {
  if (!APP_SECRET) return true; // sem segredo configurado ainda (fase de teste)
  if (!header?.startsWith('sha256=')) return false;
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(APP_SECRET), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const sig = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(raw)));
  const hex = [...sig].map((b) => b.toString(16).padStart(2, '0')).join('');
  const got = header.slice(7);
  if (got.length !== hex.length) return false;
  let diff = 0;
  for (let i = 0; i < hex.length; i++) diff |= hex.charCodeAt(i) ^ got.charCodeAt(i);
  return diff === 0;
}

/** Resposta de texto simples (só vale dentro das 24 h depois que o cliente escreveu). */
async function replyText(to: string, text: string) {
  if (!WA_TOKEN || !WA_PHONE_ID) return;
  await fetch(`${GRAPH}/${WA_PHONE_ID}/messages`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${WA_TOKEN}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ messaging_product: 'whatsapp', to, type: 'text', text: { body: text } }),
  }).catch(() => {});
}

async function proName(owner: string): Promise<string> {
  const r = await rest(`cf_whatsapp_settings?owner_id=eq.${owner}&select=payload`);
  const rows = r.ok ? await r.json() : [];
  return ((rows[0]?.payload?.pro as string) ?? '').trim() || 'o seu profissional';
}

const ORDER = ['enviada', 'entregue', 'lida'];

async function onStatus(st: { id: string; status: string; errors?: Array<{ title?: string; message?: string }> }) {
  const map: Record<string, string> = { sent: 'enviada', delivered: 'entregue', read: 'lida', failed: 'falhou' };
  const next = map[st.status];
  if (!next) return;
  const r = await rest(`cf_whatsapp_messages?wa_message_id=eq.${encodeURIComponent(st.id)}&select=id,status`);
  const rows: Array<{ id: string; status: string }> = r.ok ? await r.json() : [];
  for (const row of rows) {
    // Não volta atrás (a Meta pode mandar "entregue" depois de "lida").
    if (next !== 'falhou' && ORDER.indexOf(next) <= ORDER.indexOf(row.status)) continue;
    const err = st.errors?.[0];
    await rest(`cf_whatsapp_messages?id=eq.${row.id}`, {
      method: 'PATCH',
      body: JSON.stringify({
        status: next, updated_at: new Date().toISOString(),
        ...(next === 'falhou' ? { error: String(err?.message ?? err?.title ?? 'falhou').slice(0, 300) } : {}),
      }),
    });
  }
}

async function onMessage(m: {
  from: string; type: string; context?: { id?: string };
  button?: { payload?: string; text?: string };
  interactive?: { button_reply?: { id?: string } };
}) {
  const payload = (m.button?.payload ?? m.interactive?.button_reply?.id ?? '').toLowerCase();
  const answer = payload === 'confirmo' || payload === 'remarcar' ? payload : null;

  if (answer && m.context?.id) {
    const r = await rest(`cf_whatsapp_messages?wa_message_id=eq.${encodeURIComponent(m.context.id)}&select=id,owner_id,reply,kind`);
    const rows: Array<{ id: string; owner_id: string; reply: string | null; kind: string }> = r.ok ? await r.json() : [];
    const row = rows[0];
    if (!row) return;
    if (row.reply !== answer) {
      await rest(`cf_whatsapp_messages?id=eq.${row.id}`, {
        method: 'PATCH',
        body: JSON.stringify({ reply: answer, replied_at: new Date().toISOString(), updated_at: new Date().toISOString() }),
      });
    }
    const pro = await proName(row.owner_id);
    await replyText(m.from, answer === 'confirmo'
      ? 'Obrigado! Sua presença está confirmada. Até amanhã!'
      : `Certo! Avisamos ${pro} para combinar um novo horário com você.`);
    return;
  }

  // Qualquer outra mensagem: este número só manda avisos.
  // No Brasil o WhatsApp pode devolver o celular sem o 9 extra: compara DDD + 8 últimos dígitos.
  const from = m.from.replace(/\D/g, '');
  const key = (x: string) => (x.startsWith('55') && x.length >= 12 ? x.slice(2, 4) + x.slice(-8) : x);
  const r = await rest(`cf_whatsapp_messages?to_phone=like.*${from.slice(-8)}&select=owner_id,to_phone&order=created_at.desc&limit=20`);
  const rows: Array<{ owner_id: string; to_phone: string }> = (r.ok ? await r.json() : [])
    .filter((x: { to_phone: string }) => key(x.to_phone) === key(from));
  if (!rows.length) return; // só responde a quem já recebeu aviso do Léguno
  const pro = await proName(rows[0].owner_id);
  await replyText(m.from, `Olá! Este número só envia avisos automáticos. Para falar com ${pro}, use o contato de sempre.`);
}

Deno.serve(async (req) => {
  const url = new URL(req.url);
  if (req.method === 'GET') {
    const ok = VERIFY && url.searchParams.get('hub.mode') === 'subscribe' &&
      url.searchParams.get('hub.verify_token') === VERIFY;
    return ok
      ? new Response(url.searchParams.get('hub.challenge') ?? '', { status: 200 })
      : new Response('forbidden', { status: 403 });
  }
  if (req.method !== 'POST') return new Response('ok');

  const raw = await req.text();
  if (!(await validSignature(raw, req.headers.get('x-hub-signature-256')))) {
    // Só o tamanho do segredo (nunca o valor): a chave da Meta tem 32 caracteres.
    console.warn(`assinatura inválida (segredo colado com ${RAW_SECRET.length} caracteres; usado ${APP_SECRET.length})`);
    return new Response('assinatura inválida', { status: 401 });
  }
  const body = JSON.parse(raw || '{}');
  for (const entry of body?.entry ?? []) {
    for (const change of entry?.changes ?? []) {
      const v = change?.value ?? {};
      for (const st of v.statuses ?? []) await onStatus(st).catch((e) => console.error('status', e));
      for (const m of v.messages ?? []) await onMessage(m).catch((e) => console.error('message', e));
    }
  }
  // Sempre 200: se não, a Meta fica reenviando.
  return new Response('ok');
});
