// Edge Function "chat-ia" (Supabase, Deno) — RF33–RF47 (Agente de vIAgens).
//
// Tem DOIS modos, no mesmo endpoint (pra reaproveitar toda a parte de
// autenticação/segredo/chamada ao Gemini, sem duplicar nada):
//   - modo "chat" (padrao, quando o campo "modo" nao vem no corpo): o
//     assistente de perguntas e respostas sobre a viagem ativa, que ja
//     existia desde a v5.
//   - modo "roteiro" (v9; v15 adiciona documentacao/vacinas): o
//     usuario preenche uma pequena entrevista (destino, datas,
//     orcamento, meio de transporte, preferencias) na tela do Agente
//     de vIAgens, e esta funcao devolve um roteiro com estimativa de
//     custos, sugestoes de passagem/hospedagem/restaurante, dicas de
//     estrada (se for de carro) e uma orientacao geral sobre
//     documentacao e vacinas para o destino — tudo em texto, estimado
//     pela IA, sem consultar nenhuma fonte oficial em tempo real.
//
// Esta função existe por um motivo de segurança: a chave da API de IA é
// um segredo de verdade (diferente da anonKey do Supabase, que é
// pública por design e protegida por RLS). Ela NUNCA pode entrar no
// código do app Flutter — especialmente na versão web, onde qualquer
// pessoa consegue abrir o DevTools do navegador e ler todo o código
// JavaScript/Wasm gerado, inclusive strings "escondidas" nele.
//
// Por isso a chave fica só aqui, guardada como "secret" do projeto
// Supabase (nunca commitada no Git), e só o servidor do Google é
// chamado a partir daqui. O app Flutter chama esta função pelo SDK do
// Supabase (que já manda o token do usuário logado automaticamente), e
// o Supabase só deixa a função rodar se o usuário estiver autenticado
// (comportamento padrão — não precisa de código extra pra isso).
//
// Provedor de IA: Gemini (Google AI Studio), escolhido no lugar da
// Anthropic porque o Google AI Studio dá uma chave de API gratuita sem
// exigir cartão de crédito no cadastro — mais simples para um projeto
// de TCC. A arquitetura (chave só no servidor) é a mesma de qualquer
// provedor; se um dia for preciso trocar de novo, só este arquivo muda.
//
// Deploy (ver instruções completas na documentação do projeto):
//   supabase functions deploy chat-ia
//   supabase secrets set GEMINI_API_KEY=...

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY");
// Gemini 3.8 Flash: modelo rápido e gratuito no tier free do Google AI
// Studio, mais que suficiente pra um assistente de perguntas sobre
// gastos de viagem. Pra trocar de modelo, basta configurar o secret
// GEMINI_MODEL no Supabase (não precisa mexer no código).
//
// DEF-09: o Google aposentou os modelos usados antes aqui (gemini-3.5-flash
// e, no fallback, gemini-2.5-flash) sem avisar o app — a API passou a
// responder 404 "model ... is no longer available" (ou simplesmente nunca
// respondia, no caso do principal), o que aparecia pro usuário como
// "erro 502". Modelo e fallback atualizados pros indicados como estáveis
// pela documentação do Gemini nesta data; se o Google aposentar de novo,
// o sintoma é o mesmo (ver DEF-07 logo abaixo) e a correção é sempre
// trocar esses dois nomes de modelo.
const GEMINI_MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.8-flash";
// DEF-07: por ser um modelo recém-lançado, o Gemini (principal) pode ter
// picos de alta demanda (erro 503 "UNAVAILABLE" direto da API do Google)
// em certos horários, o que aparecia pro usuário como "erro 502" no app.
// O modelo de fallback é tentado quando o principal continua indisponível
// mesmo após o retry.
//
// DEF-10: no modo "roteiro" (resposta mais longa/pesada), já vimos os DOIS
// modelos devolverem 503 "high demand" na mesma requisição — o pico de
// demanda não é exclusivo de um modelo. Por isso o fallback agora também
// tem retry (2 tentativas, igual ao principal) em vez de uma só, dobrando
// a chance de pegar uma janela sem sobrecarga antes de desistir.
const GEMINI_MODEL_FALLBACK =
  Deno.env.get("GEMINI_MODEL_FALLBACK") ?? "gemini-3.6-flash";
// Quanto tempo esperar por uma resposta do Gemini antes de desistir dessa
// tentativa e seguir pro retry/fallback, em vez de deixar o usuário
// esperando indefinidamente por um modelo que travou. Reduzido de 20s pra
// 15s no DEF-10 pra sobrar orçamento de tempo pro retry extra do fallback
// sem estourar o timeout do app (ver GEMINI_TIMEOUT_MS * 4 + esperas entre
// tentativas = pior caso teórico, e os timeouts do lado do app em chat_service.dart).
const GEMINI_TIMEOUT_MS = 15_000;

/** Erros transitórios do Gemini (sobrecarga/limite) valem retry; os demais não. */
function erroTransitorio(status: number): boolean {
  return status === 503 || status === 429;
}

/** Uma tentativa de chamada ao Gemini, com timeout próprio. */
async function chamarGemini(
  modelo: string,
  payload: Record<string, unknown>,
): Promise<Response> {
  const url =
    `https://generativelanguage.googleapis.com/v1beta/models/` +
    `${modelo}:generateContent`;
  const controlador = new AbortController();
  const timeoutId = setTimeout(() => controlador.abort(), GEMINI_TIMEOUT_MS);
  try {
    return await fetch(url, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-goog-api-key": GEMINI_API_KEY!,
      },
      body: JSON.stringify(payload),
      signal: controlador.signal,
    });
  } finally {
    clearTimeout(timeoutId);
  }
}

/**
 * Chama o Gemini com retry (no mesmo modelo) e, se continuar indisponível,
 * cai para o modelo de fallback. Devolve a última resposta obtida (ok ou
 * não) para quem chamou decidir o que fazer — só lança se nem a rede
 * respondeu (timeout/abort), que é tratado como transitório também.
 */
async function gerarConteudoComResiliencia(
  payload: Record<string, unknown>,
  modo: string,
): Promise<Response> {
  const tentativas: Array<{ modelo: string; comRetry: boolean }> = [
    { modelo: GEMINI_MODEL, comRetry: true },
    ...(GEMINI_MODEL_FALLBACK !== GEMINI_MODEL
      ? [{ modelo: GEMINI_MODEL_FALLBACK, comRetry: true }]
      : []),
  ];

  let ultimaResposta: Response | null = null;

  for (let i = 0; i < tentativas.length; i++) {
    const { modelo, comRetry } = tentativas[i];
    const ehUltimoModeloDaLista = i === tentativas.length - 1;
    const maxTentativasModelo = comRetry ? 2 : 1;
    for (let tentativa = 1; tentativa <= maxTentativasModelo; tentativa++) {
      try {
        const resposta = await chamarGemini(modelo, payload);
        if (resposta.ok) return resposta;

        ultimaResposta = resposta;
        if (!erroTransitorio(resposta.status)) {
          // Erro que não é de sobrecarga/limite (ex.: chave inválida,
          // payload malformado, nome de modelo inválido/aposentado pelo
          // Google — DEF-09) — não adianta tentar de novo NESTE modelo,
          // mas ainda vale tentar o próximo da lista, já que o problema
          // pode ser específico deste modelo (ex.: só ele foi aposentado).
          console.error(
            `Gemini (${modelo}) recusou a requisição (tentativa ${tentativa}/${maxTentativasModelo}, modo ${modo}):`,
            resposta.status,
          );
          if (ehUltimoModeloDaLista) return resposta;
          break;
        }
        console.error(
          `Gemini (${modelo}) indisponível (tentativa ${tentativa}/${maxTentativasModelo}, modo ${modo}):`,
          resposta.status,
        );
      } catch (e) {
        // Timeout (abort) ou falha de rede: trata como transitório e
        // segue pro próxima tentativa/modelo.
        console.error(
          `Gemini (${modelo}) sem resposta em até ${GEMINI_TIMEOUT_MS}ms ` +
            `(tentativa ${tentativa}/${maxTentativasModelo}, modo ${modo}):`,
          e,
        );
      }
      const ehUltimaTentativaDesteModelo = tentativa === maxTentativasModelo;
      if (!ehUltimaTentativaDesteModelo) {
        await new Promise((r) => setTimeout(r, 700));
      }
    }
  }

  // Todas as tentativas (modelo principal + fallback) falharam por motivo
  // transitório: devolve a última resposta recebida (se houve alguma) pra
  // quem chamou extrair o texto do erro pro log.
  if (ultimaResposta) return ultimaResposta;
  throw new Error("Nenhuma resposta do Gemini (timeout em todas as tentativas).");
}

function montarSystemPromptRoteiro(entrevista: Record<string, unknown>): string {
  const meioTransporte =
    typeof entrevista?.meioTransporte === "string" ? entrevista.meioTransporte : "";

  let base =
    "Você é o Agente de vIAgens do app Viajaí Bolso. O usuário está planejando uma viagem nova e " +
    "respondeu a uma pequena entrevista (dados no JSON abaixo). Responda em PORTUGUÊS DO BRASIL, em " +
    "TEXTO SIMPLES, sem markdown (nada de **, #, numeração \"1.\", nem ```). Organize a resposta " +
    "EXATAMENTE nestas seções, cada uma começando com o título em maiúsculas seguido de dois-pontos, " +
    "com uma linha em branco antes de cada seção, e itens de lista usando \"- \" no início da linha:\n\n" +
    "ROTEIRO SUGERIDO: um roteiro dia a dia (Dia 1, Dia 2...) com 1 a 3 atividades por dia, coerente " +
    "com o destino e as preferências informadas. Se não houver datas, sugira um roteiro de 3 a 5 dias.\n" +
    "ESTIMATIVA DE CUSTOS: estimativa aproximada de gasto por categoria (passagem, hospedagem, " +
    "alimentação, passeios) e um total estimado; compare com o orçamento informado, se houver.\n" +
    "SUGESTÕES DE PASSAGEM: tipo de trajeto mais comum até o destino e uma faixa de preço aproximada.\n" +
    "SUGESTÕES DE HOSPEDAGEM: 2 ou 3 tipos de hospedagem (ex.: hostel, pousada, hotel) com faixa de " +
    "preço aproximada por noite.\n" +
    "SUGESTÕES DE RESTAURANTES: 2 ou 3 tipos de comida/experiência gastronômica típica do destino, com " +
    "faixa de preço aproximada por refeição.\n";

  if (meioTransporte.toLowerCase().includes("carro")) {
    base +=
      "DICAS PARA VIAGEM DE CARRO: já que o usuário vai de carro, dê dicas práticas sobre o trecho " +
      "aproximado, pedágios estimados, pontos de parada recomendados e documentação básica do veículo " +
      "a verificar antes de viajar.\n";
  }

  base +=
    "DOCUMENTAÇÃO E VACINAS: com base no destino informado, liste de forma GERAL os tipos de " +
    "documento que costumam ser pedidos para esse tipo de viagem (ex.: documento de identidade, " +
    "CNH, passaporte, visto) e se há alguma vacina comumente recomendada ou exigida para a região " +
    "(ex.: febre amarela). Se o destino for dentro do Brasil e não houver exigência conhecida, diga " +
    "isso claramente em vez de inventar uma exigência. Encerre esta seção deixando claro que esta é " +
    "uma orientação GERAL e ESTIMADA gerada por IA, sem consulta a fontes oficiais em tempo real, e " +
    "que o usuário deve confirmar a exigência atualizada diretamente no site oficial do governo, do " +
    "consulado/embaixada do destino ou de um posto de vacinação antes de viajar.\n";

  base +=
    "\nDeixe claro, em pelo menos uma frase, que os valores são ESTIMATIVAS geradas por IA, sem " +
    "consulta a preços reais/atuais, e que o usuário deve confirmar antes de comprar algo. Nunca " +
    "invente nomes de hotéis, companhias aéreas ou restaurantes específicos — fale sempre em termos " +
    "gerais (tipo de hospedagem, tipo de passagem, tipo de restaurante), nunca marcas reais.";

  base += "\n\nDados informados pelo usuário na entrevista (JSON):\n" + JSON.stringify(entrevista);

  return base;
}

function montarSystemPrompt(contextoViagem: unknown): string {
  let base =
    "Você é o assistente de viagens do app Viajaí Bolso, um aplicativo de " +
    "controle de gastos em viagens. Responda sempre em português do " +
    "Brasil, de forma curta, direta e simpática (poucos parágrafos, sem " +
    "listas longas). Ajude o usuário a entender os gastos da viagem, " +
    "planejar o orçamento e dar dicas práticas de economia. Se a " +
    "pergunta não tiver relação com viagens, gastos ou o uso do app, " +
    "diga educadamente que esse não é o seu foco. Nunca invente valores: " +
    "use somente os dados fornecidos abaixo sobre a viagem ativa do " +
    "usuário; se a informação pedida não estiver nesses dados, diga que " +
    "não tem essa informação disponível.";

  if (contextoViagem) {
    base +=
      "\n\nDados da viagem ativa do usuário no app agora (JSON):\n" +
      JSON.stringify(contextoViagem);
  } else {
    base += "\n\nO usuário não tem nenhuma viagem ativa cadastrada no momento.";
  }

  return base;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    if (!GEMINI_API_KEY) {
      return new Response(
        JSON.stringify({
          erro:
            "GEMINI_API_KEY não configurada no servidor. Configure o " +
            "secret no Supabase antes de usar o assistente (ver documentação).",
        }),
        {
          status: 500,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const body = await req.json();
    const mensagensRecebidas = Array.isArray(body?.mensagens)
      ? body.mensagens
      : [];
    const contextoViagem = body?.contextoViagem ?? null;
    // v9 — modo "roteiro": entrevista de planejamento de viagem (RF33-47),
    // em vez do chat livre sobre a viagem ativa (modo padrão "chat").
    const modo = body?.modo === "roteiro" ? "roteiro" : "chat";
    const entrevista =
      modo === "roteiro" && typeof body?.entrevista === "object" && body?.entrevista !== null
        ? body.entrevista as Record<string, unknown>
        : {};

    if (mensagensRecebidas.length === 0) {
      return new Response(
        JSON.stringify({ erro: "Nenhuma mensagem enviada." }),
        {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    // A API do Gemini usa role "user" (igual ao nosso "papel") e "model"
    // (em vez do nosso "assistant") — só esse mapeamento muda.
    const conteudosGemini = mensagensRecebidas
      .filter(
        (m: Record<string, unknown>) =>
          typeof m?.conteudo === "string" &&
          (m.papel === "user" || m.papel === "assistant"),
      )
      .map((m: Record<string, unknown>) => ({
        role: m.papel === "assistant" ? "model" : "user",
        parts: [{ text: String(m.conteudo) }],
      }));

    const respostaGemini = await gerarConteudoComResiliencia(
      {
        systemInstruction: {
          parts: [{
            text: modo === "roteiro"
              ? montarSystemPromptRoteiro(entrevista)
              : montarSystemPrompt(contextoViagem),
          }],
        },
        contents: conteudosGemini,
        // DEF-06: o roteiro tem várias seções (roteiro dia a dia, custos,
        // passagem, hospedagem, restaurante, às vezes carro, documentação/
        // vacinas) e o limite antigo (2560) não dava espaço suficiente para
        // todas elas — a resposta saía cortada no meio de uma seção. O
        // limite do chat comum também subiu, com a mesma folga relativa,
        // para reduzir o risco de corte em respostas um pouco mais longas.
        generationConfig: { maxOutputTokens: modo === "roteiro" ? 4096 : 1536 },
      },
      modo,
    );

    if (!respostaGemini.ok) {
      const erroTexto = await respostaGemini.text();
      console.error(
        "Erro da API do Gemini:",
        respostaGemini.status,
        erroTexto,
      );
      return new Response(
        JSON.stringify({
          erro:
            "O assistente de IA não respondeu agora. Tente novamente em instantes.",
        }),
        {
          status: 502,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const dados = await respostaGemini.json();
    const candidato = dados?.candidates?.[0];
    const partes = candidato?.content?.parts ?? [];
    let texto = partes
      .filter((p: Record<string, unknown>) => typeof p?.text === "string")
      .map((p: Record<string, unknown>) => p.text)
      .join("\n")
      .trim();

    // DEF-06: mesmo com o limite de tokens maior acima, uma resposta
    // ainda pode esgotar o orçamento de tokens antes de terminar (o
    // Gemini sinaliza isso com finishReason "MAX_TOKENS"). Antes, esse
    // caso devolvia o texto cortado no meio de uma frase/seção sem
    // nenhum aviso — o usuário não tinha como saber que faltava parte da
    // resposta. Agora isso fica explícito para quem está usando o app,
    // em vez de passar despercebido.
    if (candidato?.finishReason === "MAX_TOKENS" && texto) {
      console.error(
        "Resposta do Gemini truncada por MAX_TOKENS no modo:",
        modo,
      );
      texto +=
        "\n\n[Aviso: esta resposta foi cortada por exceder o limite de " +
        "tamanho da IA. Tente novamente ou peça uma versão mais resumida.]";
    }

    return new Response(
      JSON.stringify({
        resposta: texto || "Não consegui gerar uma resposta agora.",
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (e) {
    console.error("Erro inesperado na Edge Function chat-ia:", e);
    return new Response(
      JSON.stringify({ erro: "Erro inesperado no servidor." }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
