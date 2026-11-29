// Edge Function "excluir-conta" (Supabase, Deno) — exclusão de conta pelo
// próprio usuário (LGPD: direito de eliminação dos dados pessoais).
//
// Por que isto precisa de uma Edge Function e não pode ser feito direto
// do app Flutter com a anonKey: apagar um usuário de auth.users exige a
// "service role key" do Supabase, uma chave privilegiada que ignora RLS
// e nunca pode ir para o código do app (mesmo motivo de segurança da
// GEMINI_API_KEY na função "chat-ia"). Diferente da GEMINI_API_KEY, a
// service role key não precisa ser configurada manualmente: o Supabase
// já injeta SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY automaticamente
// como variáveis de ambiente em toda Edge Function do projeto.
//
// O que a função faz, nesta ordem:
//   1. Confirma quem está chamando, usando o token do usuário (o mesmo
//      que o app já envia automaticamente em toda chamada autenticada).
//   2. Apaga todos os arquivos do usuário no bucket "fotos" (foto de
//      perfil e comprovantes de despesa) — isso não é removido
//      automaticamente pelo banco, só os registros das tabelas.
//   3. Apaga o usuário em auth.users. As tabelas profiles, viagens,
//      despesas, conversas e mensagens têm "on delete cascade" para
//      auth.users (ver schema.sql), então todo o resto dos dados do
//      usuário é removido automaticamente pelo próprio banco nesse
//      passo — não precisamos apagar tabela por tabela aqui.
//
// Deploy (rodar na máquina com a CLI do Supabase instalada):
//   supabase functions deploy excluir-conta

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.replace(/^Bearer\s+/i, "");

    if (!token) {
      return new Response(
        JSON.stringify({ erro: "Sessão inválida. Faça login novamente." }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    // Cliente "admin", com a service role key — necessário tanto para
    // confirmar o token quanto para as ações privilegiadas abaixo.
    const supabaseAdmin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    // Passo 1 — confirma quem está chamando a partir do token recebido.
    const { data: dadosUsuario, error: erroUsuario } =
      await supabaseAdmin.auth.getUser(token);
    const usuario = dadosUsuario?.user;

    if (erroUsuario || !usuario) {
      return new Response(
        JSON.stringify({ erro: "Sessão inválida. Faça login novamente." }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const idUsuario = usuario.id;

    // Passo 2 — apaga os arquivos do usuário no bucket "fotos". Todo
    // arquivo do usuário fica sob o prefixo "<idUsuario>/..." (ver
    // storage_service.dart), então listamos essa pasta e removemos tudo.
    const { data: arquivos, error: erroListar } = await supabaseAdmin.storage
      .from("fotos")
      .list(idUsuario);

    if (!erroListar && arquivos && arquivos.length > 0) {
      const caminhos = arquivos.map((a) => `${idUsuario}/${a.name}`);
      await supabaseAdmin.storage.from("fotos").remove(caminhos);
    }

    // Passo 3 — apaga o usuário em auth.users. O "on delete cascade" das
    // tabelas profiles/viagens/despesas/conversas/mensagens cuida do
    // resto dos dados automaticamente (ver supabase/schema.sql).
    const { error: erroExcluir } =
      await supabaseAdmin.auth.admin.deleteUser(idUsuario);

    if (erroExcluir) {
      console.error("Erro ao excluir usuário:", erroExcluir);
      return new Response(
        JSON.stringify({
          erro: "Não foi possível excluir a conta agora. Tente novamente em instantes.",
        }),
        {
          status: 500,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    return new Response(JSON.stringify({ sucesso: true }), {
      status: 200,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (e) {
    console.error("Erro inesperado na Edge Function excluir-conta:", e);
    return new Response(
      JSON.stringify({ erro: "Erro inesperado no servidor." }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
