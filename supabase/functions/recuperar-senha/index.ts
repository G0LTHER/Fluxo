// Edge Function "recuperar-senha" — envia por e-mail o código de 6 dígitos.
// Duas ações:
//   { acao: "confirmar", email }   → usuário LOGADO: confirma o e-mail de recuperação
//   { acao: "recuperar", usuario } → SEM login: manda o código para o e-mail já confirmado
// Segredos necessários (Edge Functions > Secrets): BREVO_API_KEY, EMAIL_REMETENTE (e opcional EMAIL_NOME)
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});
const BREVO_KEY = Deno.env.get("BREVO_API_KEY") ?? "";
const REMETENTE = Deno.env.get("EMAIL_REMETENTE") ?? "";
const NOME = Deno.env.get("EMAIL_NOME") ?? "Fluxo";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (o: unknown, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { ...cors, "Content-Type": "application/json" } });

const sha256 = async (s: string) =>
  Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s))))
    .map((b) => b.toString(16).padStart(2, "0")).join("");
const gerarCodigo = () => String(crypto.getRandomValues(new Uint32Array(1))[0] % 1000000).padStart(6, "0");
const mascarar = (e: string) => e.replace(/^(.).*(@.*)$/, (_m, a, b) => a + "***" + b);
const emailOk = (e: string) => /^[^\s@]{1,64}@[^\s@]+\.[^\s@]{2,}$/.test(e) && e.length <= 120;

async function enviar(para: string, titulo: string, codigo: string) {
  const html = `<div style="font-family:Arial,sans-serif;max-width:420px;margin:auto;padding:24px">
    <h2 style="margin:0 0 8px">${titulo}</h2>
    <p style="color:#555">Use este código no Fluxo. Ele vale por 10 minutos.</p>
    <p style="font-size:34px;font-weight:700;letter-spacing:8px;margin:20px 0">${codigo}</p>
    <p style="color:#888;font-size:12px">Se não foi você, ignore este e-mail.</p></div>`;
  const r = await fetch("https://api.brevo.com/v3/smtp/email", {
    method: "POST",
    headers: { "api-key": BREVO_KEY, "Content-Type": "application/json", accept: "application/json" },
    body: JSON.stringify({ sender: { name: NOME, email: REMETENTE }, to: [{ email: para }], subject: `${NOME}: ${codigo} é o seu código`, htmlContent: html }),
  });
  return r.ok;
}

// um código novo no máximo a cada 60 s por pessoa
async function muitoRapido(user_id: string, tipo: string) {
  const { data } = await admin.from("recuperacao_codigos").select("criado_em").eq("user_id", user_id).eq("tipo", tipo).maybeSingle();
  return !!data && Date.now() - new Date(data.criado_em).getTime() < 60_000;
}
async function guardar(user_id: string, tipo: string, email: string, codigo: string) {
  const { error } = await admin.from("recuperacao_codigos").upsert({
    user_id, tipo, email, codigo_hash: await sha256(codigo),
    expira_em: new Date(Date.now() + 10 * 60_000).toISOString(),
    falhas: 0, bloqueado_ate: null, criado_em: new Date().toISOString(),
  });
  return !error;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (!BREVO_KEY || !REMETENTE) return json({ erro: "servico_nao_configurado" }, 503);

  let body: any = {};
  try { body = await req.json(); } catch { return json({ erro: "pedido_invalido" }, 400); }

  if (body.acao === "confirmar") {
    const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    const { data: u, error } = await admin.auth.getUser(token);
    if (error || !u?.user) return json({ erro: "sem_sessao" }, 401);
    const email = String(body.email ?? "").trim().toLowerCase();
    if (!emailOk(email)) return json({ erro: "email_invalido" }, 400);
    if (await muitoRapido(u.user.id, "confirmar")) return json({ erro: "aguarde" }, 429);
    const codigo = gerarCodigo();
    if (!(await guardar(u.user.id, "confirmar", email, codigo))) return json({ erro: "falha" }, 500);
    if (!(await enviar(email, "Confirme seu e-mail", codigo))) return json({ erro: "falha_envio" }, 502);
    return json({ ok: true, email: mascarar(email) });
  }

  if (body.acao === "recuperar") {
    const usuario = String(body.usuario ?? "").trim().toLowerCase().replace(/^@/, "");
    if (!/^[a-z0-9._-]{3,30}$/.test(usuario)) return json({ ok: true, enviado: false });
    const { data: p } = await admin.from("perfis").select("user_id,email_contato,email_verificado").eq("usuario", usuario).maybeSingle();
    if (!p || !p.email_verificado || !p.email_contato) return json({ ok: true, enviado: false });
    if (await muitoRapido(p.user_id, "recuperar")) return json({ ok: true, enviado: true, email: mascarar(p.email_contato) });
    const codigo = gerarCodigo();
    if (!(await guardar(p.user_id, "recuperar", p.email_contato, codigo))) return json({ erro: "falha" }, 500);
    if (!(await enviar(p.email_contato, "Redefinir sua senha", codigo))) return json({ erro: "falha_envio" }, 502);
    return json({ ok: true, enviado: true, email: mascarar(p.email_contato) });
  }

  return json({ erro: "acao_invalida" }, 400);
});
