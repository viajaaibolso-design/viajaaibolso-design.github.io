// Edge Function "convidar-viagem" (Supabase, Deno) — convite para viagem
// compartilhada/colaborativa (recurso premium).
//
// Por que isto precisa de uma Edge Function e não pode ser feito direto
// do app Flutter com a anonKey: para convidar alguém pelo e-mail, é
// preciso descobrir o id desse usuário — e a política de RLS de
// profiles só deixa cada usuário ver o PRÓPRIO perfil, então o app não
// consegue procurar "qual é o id de quem tem este e-mail" sozinho. Essa
// busca exige a "service role key" (mesma ideia das Edge Functions
// chat-ia e excluir-conta), que o Supabase já injeta automaticamente
// como variável de ambiente.
//
// O que a função faz, nesta ordem:
//   1. Confirma quem está chamando, a partir do token do usuário.
//   2. Confirma que quem está chamando é o DONO da viagem informada e
//      que a conta dele é premium (convidar para viagem compartilhada é
//      recurso premium — quem é convidado não precisa ser premium).
//   3. Procura, com a service role key, o usuário cujo e-mail bate com o
//      informado (na tabela profiles, que guarda uma cópia do e-mail).
//   4. Insere a linha em viagem_membros (ou devolve erro se o usuário já
//      for membro, se for o próprio dono, ou se não existir ninguém com
//      esse e-mail).
//
// Deploy (rodar na máquina com a CLI do Supabase instalada):
//   supabase functions deploy convidar-viagem

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

function resposta(corpo: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(corpo), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.replace(/^Bearer\s+/i, "");

    if (!token) {
      return resposta({ erro: "Sessão inválida. Faça login novamente." }, 401);
    }

    let corpo: { idViagem?: string; email?: string };
    try {
      corpo = await req.json();
    } catch {
      return resposta({ erro: "Requisição inválida." }, 400);
    }

    const idViagem = (corpo.idViagem ?? "").trim();
    const emailConvidado = (corpo.email ?? "").trim().toLowerCase();

    if (!idViagem || !emailConvidado) {
      return resposta({ erro: "Informe o e-mail da pessoa a convidar." }, 400);
    }

    const supabaseAdmin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    // Passo 1 — confirma quem está chamando.
    const { data: dadosUsuario, error: erroUsuario } =
      await supabaseAdmin.auth.getUser(token);
    const usuario = dadosUsuario?.user;

    if (erroUsuario || !usuario) {
      return resposta({ erro: "Sessão inválida. Faça login novamente." }, 401);
    }

    if (emailConvidado === (usuario.email ?? "").toLowerCase()) {
      return resposta({ erro: "Você já tem acesso à própria viagem." }, 400);
    }

    // Passo 2 — confirma dono da viagem + conta premium.
    const { data: viagem, error: erroViagem } = await supabaseAdmin
      .from("viagens")
      .select("id, user_id, nome")
      .eq("id", idViagem)
      .maybeSingle();

    if (erroViagem || !viagem) {
      return resposta({ erro: "Viagem não encontrada." }, 404);
    }
    if (viagem.user_id !== usuario.id) {
      return resposta(
        { erro: "Só o dono da viagem pode convidar outras pessoas." },
        403,
      );
    }

    const { data: perfilDono } = await supabaseAdmin
      .from("profiles")
      .select("premium")
      .eq("id", usuario.id)
      .maybeSingle();

    if (!perfilDono?.premium) {
      return resposta(
        {
          erro:
            "Viagens compartilhadas são um recurso Premium. Ative o Premium em Perfil para convidar outras pessoas.",
        },
        403,
      );
    }

    // Passo 3 — procura o usuário convidado pelo e-mail.
    const { data: perfilConvidado, error: erroConvidado } = await supabaseAdmin
      .from("profiles")
      .select("id, email")
      .ilike("email", emailConvidado)
      .maybeSingle();

    if (erroConvidado || !perfilConvidado) {
      return resposta(
        {
          erro:
            "Não encontramos nenhuma conta do Viajaí Bolso com esse e-mail.",
        },
        404,
      );
    }

    // Passo 4 — insere o convite (ou avisa que já existe).
    const { error: erroInsert } = await supabaseAdmin
      .from("viagem_membros")
      .insert({
        id_viagem: idViagem,
        id_usuario: perfilConvidado.id,
        email: perfilConvidado.email,
      });

    if (erroInsert) {
      if (erroInsert.code === "23505") {
        return resposta(
          { erro: "Essa pessoa já tem acesso a esta viagem." },
          409,
        );
      }
      console.error("Erro ao inserir viagem_membros:", erroInsert);
      return resposta(
        { erro: "Não foi possível enviar o convite agora. Tente novamente." },
        500,
      );
    }

    return resposta({ sucesso: true, email: perfilConvidado.email });
  } catch (e) {
    console.error("Erro inesperado na Edge Function convidar-viagem:", e);
    return resposta({ erro: "Erro inesperado no servidor." }, 500);
  }
});
