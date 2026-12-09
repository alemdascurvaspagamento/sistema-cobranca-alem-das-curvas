// Recebe os avisos do Asaas (pagamento criado, confirmado, atrasado...) e grava no banco.
// Só aceita quem manda o código secreto combinado (ASAAS_WEBHOOK_TOKEN), que o Asaas envia
// no cabeçalho "asaas-access-token". Sem ele, responde 401 e não faz nada.
// Esta função precisa ficar com a verificação de login do Supabase DESLIGADA (verify_jwt=false),
// porque o Asaas não tem login no Supabase; a proteção é o código secreto.
import { createClient } from "npm:@supabase/supabase-js@2";

function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("ok");

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  // Anota no banco os avisos recusados ou com erro, para o War Room avisar o Daniel.
  // Se a anotação falhar, nada muda na resposta ao Asaas.
  const falha = async (status: number, motivo: string, evento?: string | null) => {
    try {
      await db.rpc("cf_asaas_falha", { p_status: status, p_motivo: motivo, p_evento: evento ?? null });
    } catch (_) { /* ignora */ }
  };

  const secret = Deno.env.get("ASAAS_WEBHOOK_TOKEN") ?? "";
  const sent = req.headers.get("asaas-access-token") ?? "";
  if (!secret || !sameText(secret, sent)) {
    let evento: string | null = null;
    try {
      const t = JSON.parse(await req.text());
      if (typeof t?.event === "string") evento = t.event.slice(0, 60);
    } catch (_) { /* corpo sem JSON */ }
    await falha(401, !secret ? "código secreto não configurado no Léguno" : sent ? "código secreto diferente do combinado" : "chegou sem código secreto", evento);
    return new Response("unauthorized", { status: 401 });
  }

  let body: { event?: string; payment?: Record<string, unknown>; subscription?: Record<string, unknown> };
  try {
    body = await req.json();
  } catch {
    return new Response("json inválido", { status: 400 });
  }

  // Avisos de assinatura (removida ou inativada no Asaas).
  if (!body.payment && body.subscription) {
    const { error } = await db.rpc("cf_asaas_subscription_event", { p_event: body.event ?? "", p_sub: body.subscription });
    if (error) {
      console.error("asaas-webhook (assinatura):", error.message);
      await falha(500, "erro ao gravar aviso de assinatura", body.event);
      return new Response("erro ao gravar", { status: 500 });
    }
    return new Response("ok");
  }
  if (!body.payment) return new Response("ignorado"); // outros tipos de aviso

  const { error } = await db.rpc("cf_asaas_apply", { p_event: body.event ?? "", p_payment: body.payment });
  if (error) {
    console.error("asaas-webhook:", error.message);
    await falha(500, "erro ao gravar aviso de pagamento", body.event);
    // 500 faz o Asaas tentar de novo mais tarde.
    return new Response("erro ao gravar", { status: 500 });
  }
  return new Response("ok");
});
