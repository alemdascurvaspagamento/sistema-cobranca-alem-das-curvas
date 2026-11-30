// Decide o que mandar, sem tocar em rede nem banco (dá para testar isolado).

export type Session = { c: string; n: string; p: string; d: string; t: string };
export type Charge = { k: string; c: string; n: string; p: string; v: number; ref: string; due: string };
export type Payload = { v: number; gen: string; pro: string; sessions?: Session[]; charges?: Charge[] };

export type Settings = {
  owner_id: string;
  confirm_on: boolean;
  confirm_hour: number;
  charge_before_on: boolean;
  charge_before_days: number;
  charge_due_on: boolean;
  charge_late_on: boolean;
  charge_late_days: number;
  charge_hour: number;
  excluded_clients: string[] | null;
  payload: Payload | null;
};

export type Kind = 'confirmacao' | 'cobranca_antes' | 'cobranca_dia' | 'cobranca_atraso';

export type Outgoing = {
  kind: Kind;
  refKey: string;
  refDate: string;
  clientId: string;
  clientName: string;
  phone: string; // só dígitos, com 55
  template: string;
  params: string[];
  buttons: boolean; // confirmação leva os botões Confirmo / Preciso remarcar
};

export const TEMPLATES: Record<Kind, string> = {
  confirmacao: 'leguno_confirmacao_aula',
  cobranca_antes: 'leguno_lembrete_pagamento',
  cobranca_dia: 'leguno_lembrete_pagamento',
  cobranca_atraso: 'leguno_pagamento_em_aberto',
};

const WEEK = ['domingo', 'segunda-feira', 'terça-feira', 'quarta-feira', 'quinta-feira', 'sexta-feira', 'sábado'];

export function addDays(iso: string, n: number): string {
  const [y, m, d] = iso.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d + n));
  return dt.toISOString().slice(0, 10);
}

export function ddmm(iso: string): string {
  const [, m, d] = iso.split('-');
  return `${d}/${m}`;
}

export function weekdayLabel(iso: string): string {
  const [y, m, d] = iso.split('-').map(Number);
  return `${WEEK[new Date(Date.UTC(y, m - 1, d)).getUTCDay()]}, ${ddmm(iso)}`;
}

export function money(v: number): string {
  const [int, dec] = v.toFixed(2).split('.');
  return `R$ ${int.replace(/\B(?=(\d{3})+(?!\d))/g, '.')},${dec}`;
}

/** Telefone em formato internacional (só dígitos). `null` se não parecer um celular. */
export function normalizePhone(raw: string | null | undefined): string | null {
  let d = (raw ?? '').replace(/\D/g, '');
  if (d.startsWith('00')) d = d.slice(2);
  if (d.length === 10 || d.length === 11) d = '55' + d;
  if (d.length < 12 || d.length > 15) return null;
  return d;
}

/** Mesmo número? No Brasil o WhatsApp às vezes devolve o celular sem o 9 extra. */
export function samePhone(a: string, b: string): boolean {
  const k = (x: string) => (x.startsWith('55') && x.length >= 12 ? x.slice(2, 4) + x.slice(-8) : x);
  return a === b || k(a) === k(b);
}

function firstName(n: string): string {
  return (n.trim().split(/\s+/)[0] || n).trim();
}

/**
 * O que mandar agora para um profissional.
 * `today` é a data de hoje em São Paulo (AAAA-MM-DD) e `hour` a hora cheia.
 * Com `ignoreHour`, considera os dois horários (usado no "ver o que sai").
 */
export function plan(s: Settings, today: string, hour: number, ignoreHour = false): Outgoing[] {
  const p = s.payload;
  if (!p) return [];
  const out: Outgoing[] = [];
  const excluded = new Set(s.excluded_clients ?? []);
  const pro = (p.pro || '').trim() || 'seu profissional';

  // Confirmação na véspera: uma mensagem por cliente, com o primeiro horário do dia.
  if (s.confirm_on && (ignoreHour || hour === s.confirm_hour)) {
    const tomorrow = addDays(today, 1);
    const byClient = new Map<string, Session>();
    for (const x of p.sessions ?? []) {
      if (x.d !== tomorrow || excluded.has(x.c)) continue;
      const prev = byClient.get(x.c);
      if (!prev || (x.t || '99') < (prev.t || '99')) byClient.set(x.c, x);
    }
    for (const x of byClient.values()) {
      const phone = normalizePhone(x.p);
      out.push({
        kind: 'confirmacao',
        refKey: `${x.c}|${x.d}`,
        refDate: x.d,
        clientId: x.c,
        clientName: x.n,
        phone: phone ?? '',
        template: TEMPLATES.confirmacao,
        params: [firstName(x.n), weekdayLabel(x.d), x.t || 'no horário combinado', pro],
        buttons: true,
      });
    }
  }

  // Cobranças: antes do vencimento, no dia e (se ligado) depois do atraso.
  // Resumo muito antigo pode estar com valores desatualizados: não cobra.
  const fresh = Date.now() - Date.parse(p.gen) < 3 * 24 * 3600 * 1000;
  if (fresh && (ignoreHour || hour === s.charge_hour)) {
    for (const c of p.charges ?? []) {
      if (!(c.v > 0) || excluded.has(c.c)) continue;
      let kind: Kind | null = null;
      if (s.charge_before_on && c.due === addDays(today, s.charge_before_days)) kind = 'cobranca_antes';
      else if (s.charge_due_on && c.due === today) kind = 'cobranca_dia';
      else if (s.charge_late_on && c.due === addDays(today, -s.charge_late_days)) kind = 'cobranca_atraso';
      if (!kind) continue;
      const phone = normalizePhone(c.p);
      const when = kind === 'cobranca_dia' ? `hoje, ${ddmm(c.due)}` : `em ${ddmm(c.due)}`;
      out.push({
        kind,
        refKey: `${c.k}|${c.ref}`,
        refDate: c.due,
        clientId: c.c,
        clientName: c.n,
        phone: phone ?? '',
        template: TEMPLATES[kind],
        params: kind === 'cobranca_atraso'
          ? [firstName(c.n), pro, money(c.v), c.ref, ddmm(c.due)]
          : [firstName(c.n), pro, money(c.v), c.ref, when],
        buttons: false,
      });
    }
  }
  return out;
}
