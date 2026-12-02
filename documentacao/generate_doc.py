#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Gerador da documentação técnica e funcional do projeto Viajaí Bolso (viaja_ai_app).
Reconstrói o PDF cumulativo a partir do estado atual descrito abaixo + changelog_data.json.

Uso:
    python3 generate_doc.py
Gera: documentacao_projeto.pdf
"""

import json
import os
from reportlab.lib.pagesizes import A4
from reportlab.lib import colors
from reportlab.lib.units import cm
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.platypus import (
    SimpleDocTemplate, Paragraph, Spacer, PageBreak, Table, TableStyle,
    ListFlowable, ListItem, HRFlowable, KeepTogether
)
from reportlab.lib.enums import TA_CENTER, TA_LEFT, TA_JUSTIFY

HERE = os.path.dirname(os.path.abspath(__file__))
OUTPUT_PATH = os.path.join(HERE, "documentacao_projeto.pdf")
CHANGELOG_PATH = os.path.join(HERE, "changelog_data.json")

# Paleta baseada em lib/constants.dart do próprio app
# (atualizada na v4 para a paleta "Mapa & Bússola" do protótipo de telas)
PRIMARY = colors.HexColor("#2B4C6F")
PRIMARY_LIGHT = colors.HexColor("#5C8374")
TEXT_DARK = colors.HexColor("#2A2E35")
TEXT_GREY = colors.HexColor("#6B7178")
BG_LIGHT = colors.HexColor("#F6F2EA")
WARN = colors.HexColor("#B96550")

styles = getSampleStyleSheet()

styles.add(ParagraphStyle(
    name="CoverTitle", fontName="Helvetica-Bold", fontSize=28,
    textColor=PRIMARY, alignment=TA_CENTER, leading=34, spaceAfter=6,
))
styles.add(ParagraphStyle(
    name="CoverSubtitle", fontName="Helvetica", fontSize=14,
    textColor=TEXT_GREY, alignment=TA_CENTER, leading=20, spaceAfter=4,
))
styles.add(ParagraphStyle(
    name="CoverMeta", fontName="Helvetica", fontSize=11,
    textColor=TEXT_DARK, alignment=TA_CENTER, leading=16,
))
styles.add(ParagraphStyle(
    name="H1", fontName="Helvetica-Bold", fontSize=17,
    textColor=PRIMARY, spaceBefore=18, spaceAfter=10,
))
styles.add(ParagraphStyle(
    name="H2", fontName="Helvetica-Bold", fontSize=13,
    textColor=TEXT_DARK, spaceBefore=12, spaceAfter=6,
))
styles.add(ParagraphStyle(
    name="H3", fontName="Helvetica-Bold", fontSize=11,
    textColor=PRIMARY_LIGHT, spaceBefore=8, spaceAfter=4,
))
styles.add(ParagraphStyle(
    name="BodyText2", fontName="Helvetica", fontSize=9.7,
    textColor=TEXT_DARK, leading=14, alignment=TA_JUSTIFY, spaceAfter=6,
))
styles.add(ParagraphStyle(
    name="BulletText", fontName="Helvetica", fontSize=9.7,
    textColor=TEXT_DARK, leading=13.5, alignment=TA_LEFT,
))
styles.add(ParagraphStyle(
    name="Small", fontName="Helvetica", fontSize=8.3,
    textColor=TEXT_GREY, leading=11,
))
styles.add(ParagraphStyle(
    name="CellHead", fontName="Helvetica-Bold", fontSize=8.7,
    textColor=colors.white, leading=11,
))
styles.add(ParagraphStyle(
    name="Cell", fontName="Helvetica", fontSize=8.7,
    textColor=TEXT_DARK, leading=11.5,
))
styles.add(ParagraphStyle(
    name="ChangelogTitle", fontName="Helvetica-Bold", fontSize=12,
    textColor=PRIMARY, spaceBefore=10, spaceAfter=2,
))

story = []


def h1(text):
    story.append(Paragraph(text, styles["H1"]))
    story.append(HRFlowable(width="100%", thickness=1, color=PRIMARY_LIGHT, spaceAfter=8))


def h2(text):
    story.append(Paragraph(text, styles["H2"]))


def h3(text):
    story.append(Paragraph(text, styles["H3"]))


def body(text):
    story.append(Paragraph(text, styles["BodyText2"]))


def bullets(items):
    story.append(ListFlowable(
        [ListItem(Paragraph(i, styles["BulletText"]), leftIndent=6, bulletColor=PRIMARY) for i in items],
        bulletType="bullet", start="•", leftIndent=14, spaceBefore=2, spaceAfter=8,
    ))


def make_table(header, rows, col_widths):
    data = [[Paragraph(h, styles["CellHead"]) for h in header]]
    for r in rows:
        data.append([Paragraph(str(c), styles["Cell"]) for c in r])
    t = Table(data, colWidths=col_widths, repeatRows=1)
    t.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), PRIMARY),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, BG_LIGHT]),
        ("GRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#D9D9D9")),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("TOPPADDING", (0, 0), (-1, -1), 5),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
        ("LEFTPADDING", (0, 0), (-1, -1), 6),
        ("RIGHTPADDING", (0, 0), (-1, -1), 6),
    ]))
    story.append(t)
    story.append(Spacer(1, 10))


# =========================================================================
# CAPA
# =========================================================================
story.append(Spacer(1, 6 * cm))
story.append(Paragraph("Viajaí Bolso", styles["CoverTitle"]))
story.append(Paragraph("Documentação Técnica e Funcional do Projeto", styles["CoverSubtitle"]))
story.append(Spacer(1, 1.2 * cm))
story.append(Paragraph("App de controle de gastos em viagens — Flutter", styles["CoverMeta"]))
story.append(Spacer(1, 2 * cm))
story.append(Paragraph(
    "Projeto desenvolvido como trabalho de conclusão do 3º período do curso de "
    "Análise e Desenvolvimento de Sistemas, em fase de evolução para se tornar "
    "um aplicativo funcional completo.", styles["CoverMeta"]
))
story.append(Spacer(1, 3 * cm))
story.append(Paragraph("Documento gerado e atualizado automaticamente a cada alteração relevante no código.",
                        styles["Small"]))
story.append(PageBreak())

# =========================================================================
# 1. VISÃO GERAL
# =========================================================================
h1("1. Visão Geral do Projeto")
body(
    "O <b>Viajaí Bolso</b> é um aplicativo mobile (Flutter) para controle financeiro de viagens: "
    "o usuário cadastra viagens — cada uma com destino, período e orçamento — e registra despesas "
    "associadas a cada viagem, categorizadas (alimentação, transporte, etc.), acompanhando o quanto "
    "já foi gasto em relação ao orçamento definido."
)
body(
    "O projeto nasceu como protótipo de conclusão do 3º período do curso de Análise e Desenvolvimento "
    "de Sistemas e agora está em evolução para se tornar um aplicativo funcional completo, a ser "
    "apresentado como projeto final do curso. Este documento acompanha essa evolução: a cada mudança "
    "relevante no código, uma nova seção é adicionada ao <b>Histórico de Alterações</b> (seção 7), "
    "mantendo sempre a descrição das seções anteriores atualizada com o estado mais recente do app."
)

h2("1.1 Principais dependências (pubspec.yaml)")
make_table(
    ["Pacote", "Finalidade"],
    [
        ["supabase_flutter", "Cliente oficial do Supabase: autenticação, banco de dados (Postgres) e armazenamento de arquivos"],
        ["image_picker / image_picker_for_web", "Seleção de fotos (perfil, viagem e comprovante de despesa), enviadas ao Supabase Storage"],
        ["intl", "Suporte a internacionalização/formatação (incluído, uso pontual)"],
        ["http (v4)", "Consulta à API pública de câmbio (open.er-api.com) usada na conversão de moeda da tela inicial"],
    ],
    [4.5 * cm, 11 * cm],
)

h2("1.2 Arquitetura em camadas")
body(
    "O código em <font face='Courier'>lib/</font> está organizado em três camadas, sem uso de "
    "gerenciador de estado externo (Provider, Riverpod, Bloc) — o controle de estado é feito "
    "manualmente com <font face='Courier'>setState</font>:"
)
bullets([
    "<b>constants.dart</b> — configurações globais: URL/chave do projeto Supabase e paleta de cores do app.",
    "<b>models/</b> — classes de dados puras (Despesa, Categoria, Usuario, Viagem), cada uma com "
    "método <font face='Courier'>fromJson</font> para converter a resposta do banco.",
    "<b>services/</b> — camada de acesso ao Supabase (AuthService, ViagemService, DespesaService, "
    "DashboardService, StorageService) e à API de câmbio (CurrencyService, v4), usando "
    "<font face='Courier'>supabase_flutter</font> e <font face='Courier'>http</font>. O ChatService (v5) "
    "também entra aqui, mas não chama nenhuma API de IA diretamente — ele aciona uma Edge Function do "
    "Supabase, que é quem de fato fala com o provedor de IA (ver seção 3.4).",
    "<b>utils/</b> (v4) — funções auxiliares puras, sem estado: lista de moedas e formatação de valores "
    "(moedas.dart) e geração do CSV de exportação de despesas (exportacao.dart).",
    "<b>screens/</b> — telas do app, que chamam os services diretamente (não há camada intermediária "
    "de controller/repository).",
])
body(
    "<b>Atualização (v2):</b> o app não depende mais de um servidor próprio — desde a migração para o "
    "Supabase (seção 7, versão 2), o backend é hospedado, acessado sempre via HTTPS, com a segurança de "
    "cada usuário só acessar os próprios dados garantida por políticas de Row Level Security (RLS) "
    "diretamente no banco (ver <font face='Courier'>supabase/schema.sql</font>)."
)

h2("1.3 Acesso direto ao app (versão web)")
body(
    "<b>Atualização (v3):</b> a cada atualização enviada ao repositório, o GitHub Actions gera "
    "automaticamente a versão web do app e publica no GitHub Pages, gerando um link direto para "
    "acesso pelo navegador, sem necessidade de instalar nada — útil para demonstração na banca "
    "(ver seção 7, versão 3). <b>Atualização (v11):</b> o repositório foi renomeado para que o "
    "link ficasse mais curto, sem o sufixo com o nome do projeto (ver seção 7, versão 11):"
)
bullets([
    "<font face='Courier'>https://viajaaibolso-design.github.io/</font>",
])

story.append(PageBreak())

# =========================================================================
# 2. MODELOS DE DADOS
# =========================================================================
h1("2. Modelos de Dados (lib/models)")

h2("2.1 Despesa e Categoria — despesa.dart")
body("Representa uma despesa individual vinculada a uma viagem e a uma categoria.")
make_table(
    ["Campo (Despesa)", "Tipo", "Descrição"],
    [
        ["idDespesa", "String?", "Identificador único (uuid gerado pelo Supabase)"],
        ["descricao", "String", "Descrição da despesa"],
        ["valor", "double", "Valor gasto"],
        ["data / hora", "String / String?", "Data e hora do gasto"],
        ["formaPagamento", "String", "Ex.: Cartão de crédito, Débito, Dinheiro, Pix, Outros"],
        ["idViagem / idCategoria", "String", "Referências (uuid) à viagem e categoria associadas"],
        ["categoria / icone", "String? / String?", "Nome e ícone da categoria (via join com categorias)"],
        ["fotoUrl (v4)", "String?", "URL do comprovante anexado (Supabase Storage), RF22"],
    ],
    [4.5 * cm, 3 * cm, 8 * cm],
)
body("A classe <b>Categoria</b> representa uma categoria de despesa (id, nome, ícone), lida do banco.")

h2("2.2 Usuario — usuario.dart")
make_table(
    ["Campo", "Tipo", "Descrição"],
    [
        ["idUsuario", "String", "Identificador do usuário (uuid do Supabase Auth)"],
        ["nome / email", "String", "Dados básicos de cadastro"],
        ["fotoUrl", "String?", "URL pública da foto de perfil no Supabase Storage"],
        ["moedaPadrao", "String", "Moeda padrão do usuário (default: 'BRL') — RF29, também usada na conversão da home (RF52/RF53)"],
        ["viagemAtivaId (v4)", "String?", "Viagem escolhida manualmente como ativa no dashboard (RF14); null = automático"],
    ],
    [4.5 * cm, 3 * cm, 8 * cm],
)

h2("2.3 Viagem — viagem.dart")
make_table(
    ["Campo", "Tipo", "Descrição"],
    [
        ["idViagem", "String?", "Identificador da viagem (uuid)"],
        ["nome / destino", "String", "Nome e destino da viagem"],
        ["fotoUrl", "String?", "URL pública da foto da viagem no Supabase Storage"],
        ["dataInicio / dataFim", "String", "Período da viagem (AAAA-MM-DD)"],
        ["orcamento", "double", "Orçamento definido para a viagem"],
        ["totalGasto / percentualGasto", "double", "Valores agregados, calculados pela view viagens_resumo no banco"],
        ["idUsuario", "String?", "Dono da viagem"],
        ["moedaLocal (v4)", "String", "Moeda do destino (default: 'BRL') — RF52, definida ao cadastrar a viagem"],
    ],
    [4.5 * cm, 3 * cm, 8 * cm],
)

h2("2.4 MensagemChat (v5) — mensagem_chat.dart")
body(
    "Representa uma mensagem do assistente de IA (v5 — ver nota sobre a renumeração desse recurso na "
    "seção 6), seja do usuário ou da resposta gerada pelo Gemini. Persistida na tabela "
    "<font face='Courier'>mensagens</font> do Supabase."
)
make_table(
    ["Campo", "Tipo", "Descrição"],
    [
        ["conversaId", "String", "Conversa à qual a mensagem pertence (tabela conversas)"],
        ["papel", "String", "'user' (pergunta do usuário) ou 'assistant' (resposta da IA)"],
        ["conteudo", "String", "Texto da mensagem"],
        ["criadoEm", "DateTime?", "Data/hora de envio"],
    ],
    [4.5 * cm, 3 * cm, 8 * cm],
)

story.append(PageBreak())

# =========================================================================
# 3. SERVIÇOS (SUPABASE)
# =========================================================================
h1("3. Serviços — Integração com o Supabase (lib/services)")
body(
    "Desde a versão 2 (seção 7), os serviços não fazem mais requisições HTTP a um servidor próprio: "
    "eles usam o cliente <font face='Courier'>supabase_flutter</font> para falar direto com a "
    "autenticação, o banco Postgres e o armazenamento de arquivos do projeto Supabase. A segurança — "
    "cada usuário só acessa os próprios dados — é garantida por políticas de Row Level Security (RLS) "
    "no banco, não por checagens manuais no app (ver <font face='Courier'>supabase/schema.sql</font>)."
)

h2("3.1 AuthService — autenticação e perfil")
make_table(
    ["Método", "Recurso do Supabase", "Função"],
    [
        ["cadastrar(nome, email, senha)", "auth.signUp", "Cria uma nova conta (dispara e-mail de confirmação)"],
        ["login(email, senha)", "auth.signInWithPassword", "Autentica o usuário"],
        ["logoff()", "auth.signOut", "Encerra a sessão (local e no Supabase)"],
        ["recuperarSenha(email)", "auth.resetPasswordForEmail", "Envia código de recuperação por e-mail"],
        ["redefinirSenha(...)", "auth.verifyOTP + auth.updateUser", "Valida o código e define a nova senha"],
        ["getPerfil(idUsuario)", "tabela profiles", "Busca os dados do perfil"],
        ["atualizarPerfil(...)", "tabela profiles + auth.updateUser", "Atualiza nome, e-mail, moeda e/ou foto"],
        ["alterarSenha(...)", "auth.signInWithPassword + auth.updateUser", "Reautentica e troca a senha"],
        ["uploadFotoPerfil(...)", "Storage (bucket fotos)", "Envia a foto de perfil e devolve a URL pública"],
        ["excluirConta(senhaAtual) (v15)", "auth.signInWithPassword + Edge Function excluir-conta", "Reautentica e então apaga arquivos do usuário no Storage e a conta em auth.users (cascade apaga o resto)"],
    ],
    [5 * cm, 4.7 * cm, 5.8 * cm],
)

h2("3.2 ViagemService, DespesaService e DashboardService")
make_table(
    ["Classe / Método", "Recurso do Supabase", "Função"],
    [
        ["ViagemService.listar(idUsuario)", "view viagens_resumo", "Lista as viagens do usuário (já com totais calculados)"],
        ["ViagemService.cadastrar / atualizar / remover", "tabela viagens", "CRUD de viagens"],
        ["ViagemService.definirViagemAtiva(...) (v4)", "tabela profiles", "RF14 — grava a viagem escolhida como ativa"],
        ["DespesaService.listar(idViagem)", "tabela despesas (+ join categorias)", "Lista despesas de uma viagem"],
        ["DespesaService.listarCategorias()", "tabela categorias", "Lista categorias disponíveis"],
        ["DespesaService.cadastrar / atualizar / remover", "tabela despesas", "CRUD de despesas (agora inclui foto_url)"],
        ["DashboardService.getDashboard(idUsuario)", "consultas combinadas", "Monta viagem ativa (manual ou automática, v4), gastos de hoje, maior gasto e últimas despesas; as 5 consultas rodam em paralelo com Future.wait em vez de uma atrás da outra (v13)"],
        ["StorageService.upload(...)", "Storage (bucket fotos)", "Upload genérico (fotos de perfil/viagem, comprovantes e exportações CSV)"],
    ],
    [5.8 * cm, 4.7 * cm, 5 * cm],
)
body(
    "<b>Observação técnica:</b> a checagem de dono dos dados (usuário só vê as próprias viagens/despesas) "
    "agora é feita pelo banco via RLS, não pelo código do app — isso reduz o risco de um bug no client "
    "expor dados de outro usuário. Erros ainda são tratados de forma genérica nas telas (mensagem fixa "
    "\"Erro de conexão com o servidor\"); mensagens mais específicas por tipo de erro continuam sendo um "
    "ponto de melhoria."
)

h2("3.3 CurrencyService (v4) — conversão de câmbio")
body(
    "Novo serviço que consulta a API pública e gratuita <font face='Courier'>open.er-api.com</font> "
    "(sem necessidade de chave) para converter o total gasto da viagem (na moeda local) para a moeda "
    "padrão do usuário, usada na tela inicial (RF52/RF53). As cotações ficam em cache na memória do "
    "app por 6 horas, guardando também o horário da última consulta para exibir ao usuário (RNF23). Se "
    "a API estiver indisponível, a tela inicial mostra \"Conversão indisponível no momento\" em vez de "
    "travar ou quebrar (RNF17)."
)

h2("3.4 ChatService (v5) — assistente de IA")
body(
    "Serviço do assistente de viagem por IA (v5 — ver nota sobre a renumeração desse recurso na seção "
    "6). É importante destacar uma decisão de "
    "arquitetura: o <b>app nunca fala diretamente com a API de IA</b>. A chave dessa API é um "
    "segredo de verdade — diferente da anonKey do Supabase, que é pública por design e só é segura "
    "porque toda consulta passa pelas políticas de RLS do banco. Se essa chave fosse colocada "
    "no código do app, ela ficaria exposta por completo na versão web (qualquer pessoa consegue abrir o "
    "DevTools do navegador e ler o código gerado). Por isso, entre o app e o provedor de IA existe uma "
    "<b>Edge Function do Supabase</b> (<font face='Courier'>supabase/functions/chat-ia</font>), que roda "
    "no servidor e é a única parte do sistema que conhece a chave — guardada como \"secret\" do projeto, "
    "nunca commitada no Git."
)
body(
    "<b>Provedor de IA: Gemini (Google AI Studio).</b> O plano inicial era usar a API da Anthropic "
    "(Claude), mas ela exige cartão de crédito já no cadastro — mesmo para liberar o crédito gratuito de "
    "teste. Como o Google AI Studio oferece uma chave de API gratuita sem exigir cartão, o provedor foi "
    "trocado. A arquitetura (chave só no servidor, dentro da Edge Function) não muda com o provedor "
    "escolhido; se um dia for preciso trocar de novo, apenas o arquivo da Edge Function precisa mudar."
)
make_table(
    ["Método / Componente", "Recurso", "Função"],
    [
        ["ChatService.obterOuCriarConversa()", "tabela conversas", "Recupera a conversa mais recente do usuário ou cria uma nova"],
        ["ChatService.listarMensagens(...)", "tabela mensagens", "Carrega o histórico salvo ao abrir a tela"],
        ["ChatService.enviarMensagem(...)", "tabela mensagens + Edge Function chat-ia (modo chat)", "Salva a pergunta, aciona a Edge Function com o histórico e o contexto da viagem ativa, e salva a resposta. Timeout de 65s (DEF-10, v18)."],
        ["ChatService.planejarViagem(...) (v9)", "tabela mensagens + Edge Function chat-ia (modo roteiro)", "Salva o resumo da entrevista de planejamento como pergunta, aciona a Edge Function pedindo um roteiro, e salva a resposta. Timeout de 75s (DEF-10, v18)."],
        ["Edge Function chat-ia (Deno)", "API do Gemini (Google AI Studio)", "Único ponto do sistema que guarda a chave da API; monta o prompt (modo chat ou roteiro) e devolve a resposta gerada"],
        ["AuthService.excluirConta(...) (v15)", "Edge Function excluir-conta (Deno)", "Apaga os arquivos do usuário no Storage e o usuário em auth.users com a service role key (cascade apaga profiles/viagens/despesas/conversas/mensagens)"],
    ],
    [5.8 * cm, 4.7 * cm, 5 * cm],
)
body(
    "No modo chat (padrão), o prompt enviado ao Gemini inclui um resumo da viagem ativa do usuário "
    "(nome, destino, orçamento, total gasto, percentual do orçamento e últimas despesas), permitindo "
    "respostas contextualizadas (ex.: \"quanto já gastei hoje?\"). Apenas usuários autenticados "
    "conseguem acionar a função — comportamento padrão do Supabase para Edge Functions, sem "
    "necessidade de código extra."
)
body(
    "<b>Modo roteiro (v9):</b> quando o usuário preenche a entrevista de planejamento (destino, datas, "
    "orçamento, meio de transporte e preferências) na tela do Agente de vIAgens, a mesma Edge Function "
    "chat-ia é chamada com <font face='Courier'>modo:'roteiro'</font> e esses dados, mas com um prompt "
    "diferente: pede ao Gemini um roteiro dia a dia, estimativa de custos por categoria, sugestões de "
    "passagem/hospedagem/restaurante (faixas de preço aproximadas, nunca marcas ou preços reais), se "
    "o meio de transporte for carro, dicas de estrada (trecho, pedágio estimado, pontos de parada, "
    "documentação do veículo) e, desde a v15, uma orientação geral sobre que tipos de documento "
    "(identidade, CNH, passaporte, visto) e vacina costumam ser pedidos para o destino informado. O "
    "prompt instrui o modelo a deixar claro que tudo é estimativa — não há consulta a nenhuma API de "
    "passagem/hospedagem real nem a fonte oficial de visto/vacina em tempo real, por decisão do "
    "usuário (ver seção 6) — e a recomendar a confirmação no site oficial do governo, consulado/"
    "embaixada ou posto de vacinação antes de viajar. A resposta entra no histórico da conversa como "
    "uma mensagem do assistente, igual a qualquer resposta do modo chat."
)

story.append(PageBreak())

# =========================================================================
# 4. TELAS E FUNCIONALIDADES
# =========================================================================
h1("4. Telas e Funcionalidades (lib/screens)")

screens = [
    ("SplashScreen", "Tela inicial. Exibe a logo por 2 segundos e verifica se há uma sessão ativa no "
     "Supabase Auth. Se houver, leva direto ao MainScreen; senão, à tela de Login."),
    ("LoginScreen", "Login com e-mail e senha, opção de mostrar/ocultar senha, links para "
     "\"Esqueci minha senha\" e \"Cadastre-se\". Em caso de sucesso, o Supabase Auth já mantém a sessão "
     "salva automaticamente e o app abre o MainScreen."),
    ("CadastroScreen", "Cadastro de novo usuário (nome, e-mail, senha, confirmação de senha) com "
     "aceite obrigatório dos Termos de Uso — o texto \"Termos de Uso e Política de Privacidade\" agora "
     "é um link que abre a TermosScreen (v4)."),
    ("RecuperarSenhaScreen", "Fluxo de recuperação de senha em duas etapas: solicitar código por "
     "e-mail e, em seguida, informar o código recebido junto com a nova senha."),
    ("MainScreen", "Shell de navegação principal, com barra inferior de 5 abas: Início (Dashboard), "
     "Viagens, Despesas, Agente (v5/v6) e Perfil."),
    ("DashboardScreen", "Tela inicial pós-login: saudação personalizada, resumo da viagem ativa — manual "
     "ou automática (RF14, v4) — na moeda local da viagem, com indicador circular de progresso (fica "
     "terracota quando o orçamento estoura); tocar no indicador alterna entre mostrar o percentual "
     "gasto e o saldo real restante (orçamento menos total gasto, já formatado na moeda da viagem), "
     "com um rótulo \"toque p/ saldo\"/\"toque p/ %\" indicando a ação disponível (v12). Mostra também "
     "valor convertido para a moeda padrão do usuário com seletor de moeda e horário da cotação "
     "(RF52/RF53, v4), gastos do dia, maior gasto e lista das despesas mais recentes com botão "
     "\"Ver todas\" agora funcional (RF28, v4). Suporta pull-to-refresh."),
    ("ViagensScreen", "Lista todas as viagens cadastradas em cards (foto, nome, destino, datas, "
     "progresso do orçamento), com opções de editar e excluir cada viagem, marcar/desmarcar como "
     "viagem ativa do dashboard (ícone de estrela, RF14, v4), e botão para cadastrar uma nova."),
    ("NovaViagemScreen", "Formulário de criação/edição de viagem: foto (câmera/galeria), nome, "
     "destino, datas de início e fim, orçamento e moeda local do destino (RF52, v4). Selecionar "
     "uma data no passado mostra um alerta não-bloqueante, e o campo de orçamento bloqueia "
     "valores negativos (v20)."),
    ("DespesasScreen", "Seleciona uma viagem e lista suas despesas, com filtro por categoria. O "
     "cadastro de despesa (painel deslizante) é sempre preenchido manualmente, com um anexo de foto do "
     "comprovante simples e opcional (RF22, v4/v8) — sem nenhuma leitura automática por IA; a leitura "
     "automática de nota fiscal por foto (v6) e por QR Code (v7) foi removida na v8, por decisão do "
     "usuário. Permite editar e excluir despesas pelo mesmo formulário. Mostra o total das despesas "
     "filtradas numa barra fixa na parte inferior e permite exportá-las em CSV (RF23, v4, via link do "
     "Supabase Storage). O botão de nova despesa (\"+\") fica como ícone discreto no canto superior "
     "direito da barra de título, ao lado do botão de exportar (v8) — antes era um botão flutuante que "
     "sobrepunha a barra do Total."),
    ("PerfilScreen", "Exibe e permite editar os dados do usuário (foto, nome, e-mail), alterar a "
     "senha, escolher a moeda padrão (RF29, v4) e encerrar a sessão (logoff). Dá acesso às novas telas "
     "de Configurações, Sobre o app e Suporte (RF30/RF31/RF32, v4). Desde a v15, também permite "
     "excluir a conta (LGPD — direito de eliminação dos dados pessoais), com reautenticação por "
     "senha e dupla confirmação antes da exclusão definitiva."),
    ("ConfiguracoesScreen (v4)", "Preferência de notificações e atalho para os Termos de Uso (RF30)."),
    ("SobreScreen (v4)", "Informações sobre o app (versão, descrição, contexto do TCC) e atalho para "
     "os Termos de Uso (RF31)."),
    ("SuporteScreen (v4)", "Canal de contato (e-mail copiável) e perguntas frequentes (RF32)."),
    ("TermosScreen (v4)", "Conteúdo real dos Termos de Uso e Política de Privacidade, atendendo à LGPD "
     "(RF07/RNF14) — antes era só um texto estático sem tela própria."),
    ("ChatScreen (v5/v6/v9)", "Tela do Agente de vIAgens — renomeada na v6 de \"Assistente de IA\" "
     "para \"Agente de vIAgens\", já alinhada com a terminologia do levantamento de requisitos. Tem "
     "dois modos: o chat livre de perguntas e respostas sobre a viagem ativa (v5), e, desde a v9, o "
     "botão \"Planejar viagem com IA\" (logo abaixo da barra de título), que abre um formulário de "
     "entrevista (destino, datas, orçamento, meio de transporte, preferências) e devolve, como uma "
     "mensagem do agente no próprio chat, um roteiro dia a dia com estimativa de custos e sugestões de "
     "passagem/hospedagem/restaurante — e dicas de estrada, se o meio de transporte for carro. Balões "
     "de mensagem (usuário à direita, agente à esquerda), indicador de \"digitando...\" enquanto "
     "aguarda a resposta, e histórico persistido no banco (recarregado toda vez que a tela é aberta). "
     "Desde a v15, a resposta do modo roteiro também inclui uma orientação geral sobre documentação "
     "e vacinas para o destino. A entrevista de planejamento usa o mesmo alerta de data no passado "
     "e o mesmo bloqueio de orçamento negativo do cadastro de viagem (v20). Ainda não é o Agente "
     "de vIAgens completo (RF33–RF47) — integração com APIs reais de passagem/hospedagem e "
     "exigências oficiais de visto/vacina em tempo real seguem fora do escopo (ver seção 6)."),
]

for name, desc in screens:
    story.append(KeepTogether([Paragraph(name, styles["H3"]), Paragraph(desc, styles["BodyText2"])]))

story.append(PageBreak())

# =========================================================================
# 5. FLUXO DE NAVEGAÇÃO
# =========================================================================
h1("5. Fluxo de Navegação")
body("Resumo do fluxo entre as telas do aplicativo, a partir da inicialização:")
bullets([
    "<b>Splash</b> → verifica sessão salva → <b>Login</b> (se não houver sessão) ou <b>MainScreen</b> "
    "(se já houver uma sessão salva).",
    "<b>Login</b> → sucesso leva ao <b>MainScreen</b>; \"Cadastre-se\" leva ao <b>Cadastro</b>; "
    "\"Esqueci minha senha\" leva à <b>Recuperação de Senha</b>.",
    "<b>MainScreen</b> organiza 5 abas fixas: <b>Dashboard</b> | <b>Viagens</b> (→ Nova/Editar Viagem) "
    "| <b>Despesas</b> (formulário em painel deslizante) | <b>Agente</b> (v5, chat de IA, renomeado na "
    "v6 de \"Assistente\") | <b>Perfil</b>.",
    "<b>Perfil → Sair da conta</b> encerra a sessão e retorna à tela de <b>Login</b>, limpando todo o "
    "histórico de navegação.",
])

story.append(PageBreak())

# =========================================================================
# 6. ESTADO ATUAL E PONTOS DE EVOLUÇÃO
# =========================================================================
h1("6. Estado Atual e Pontos de Evolução")
body(
    "Como protótipo acadêmico, o app já demonstra o fluxo completo de cadastro, login, gestão de "
    "viagens e despesas. Os pontos abaixo estão mapeados como próximos passos para transformá-lo em "
    "um app funcional completo — úteis tanto para o planejamento das próximas entregas quanto para a "
    "banca de apresentação:"
)
body(
    "<b>Nota sobre a renumeração dos requisitos do Agente de IA:</b> o levantamento de requisitos foi "
    "atualizado entre a v5 e a v6 deste documento, e a numeração RF33–RF40 (usada na versão 5 deste "
    "documento) mudou de significado. No levantamento atual, RF33–RF47 correspondem ao <b>Agente de "
    "vIAgens</b> — um consultor de viagens completo (entrevista prévia, roteiro com gastos estimados, "
    "indicação de passagens/hospedagem/restaurantes, apoio a trajetos de carro e orientação sobre "
    "documentação e vacinas). Na v9, o usuário decidiu avançar parte desse bloco sem esperar a validação "
    "completa com o orientador: entrevista prévia, roteiro com gastos estimados, sugestões de passagem/"
    "hospedagem/restaurante, apoio a viagens de carro e, desde a v15, uma orientação geral sobre "
    "documentação e vacinas para o destino já estão implementados (seção 3.4), sempre como estimativa "
    "da própria IA — a decisão entre usar só a IA ou integrar APIs reais de viagem/fontes oficiais "
    "(preços reais de passagem/hospedagem, exigências oficiais de visto/vacina) foi resolvida a favor "
    "de usar só a IA, por ser mais simples e gratuito para o escopo do TCC, com o texto da resposta "
    "sempre deixando claro que é uma estimativa geral e recomendando a confirmação em fonte oficial. "
    "Uma eventual evolução para dados reais de preço e exigências oficiais continua dependendo de "
    "validação com o orientador."
)
bullets([
    "<b>Resolvido na v2:</b> o backend deixou de ser um servidor fixo em IP local — agora é o Supabase, "
    "acessado via HTTPS, com autenticação e regras de acesso reais (RLS).",
    "<b>Resolvido na v3:</b> o app passou a ter um link direto e público, gerado automaticamente a cada "
    "atualização do código (GitHub Actions + GitHub Pages) — não é mais necessário instalar nada para "
    "demonstrá-lo. Primeiro deploy já confirmado funcionando.",
    "<b>Resolvido na v4:</b> nova paleta de cores, câmbio na tela inicial, seleção manual de viagem "
    "ativa, seletor de moeda padrão, telas de Configurações/Sobre/Suporte, Termos de Uso com conteúdo "
    "real, anexo de comprovante e exportação de despesas em CSV — ver seção 7, versão 4.",
    "<b>Resolvido na v5:</b> assistente de viagem por IA (chat simples, ver nota de renumeração acima), "
    "com a chave da API do Gemini protegida no servidor (Edge Function do Supabase) em vez de embutida "
    "no app — ver seção 7, versão 5.",
    "<b>Resolvido na v6:</b> leitura automática de notas fiscais por visão computacional (RF48–RF51), "
    "reaproveitando a mesma Edge Function/chave de IA do assistente — ver seção 7, versão 6.",
    "<b>Resolvido na v7:</b> segundo caminho de leitura de nota fiscal, agora pelo QR Code da NFC-e "
    "(decodificado localmente no aparelho, sem IA nesse passo), com uma nova Edge Function que consulta "
    "a nota direto no site da Receita e usa o Gemini só para ler o texto da página — cobertura inicial "
    "limitada a notas da Paraíba (PB), com fallback automático para o fluxo por foto/manual nos demais "
    "casos — ver seção 7, versão 7.",
    "<b>Resolvido na v8:</b> removida a leitura automática de nota fiscal (os dois caminhos, por foto "
    "da v6 e por QR Code da v7) — depois de ver a função funcionando de verdade na tela de despesas, o "
    "usuário decidiu simplificar o fluxo de cadastro: agora é sempre manual, com um anexo de foto do "
    "comprovante simples e opcional (RF22), sem nenhuma chamada de IA nesse passo. Também foi corrigido "
    "o botão \"+\" de nova despesa, que como FloatingActionButton ficava sobrepondo o valor do Total na "
    "parte inferior da tela — ver seção 7, versão 8.",
    "<b>Resolvido na v9:</b> parte do Agente de vIAgens completo (RF33–RF47) avançada sem esperar a "
    "validação formal com o orientador, por decisão do usuário: entrevista prévia de planejamento, "
    "roteiro dia a dia com estimativa de custos, sugestões de passagem/hospedagem/restaurante e apoio a "
    "viagens de carro — tudo reaproveitando a mesma Edge Function/chave de IA do chat (modo \"roteiro\" "
    "em vez de \"chat\"), sempre como estimativa da IA, sem integrar nenhuma API real de preços — ver "
    "seção 7, versão 9.",
    "<b>Resolvido na v10:</b> corrigido um bug real na exportação de despesas (RF23) — o CSV era "
    "montado com <font face='Courier'>codeUnits</font> em vez de UTF-8 de verdade, o que corrompia "
    "qualquer caractere fora do alfabeto latino básico (ex.: emoji numa descrição de despesa) na hora "
    "de virar bytes para o upload. Passou a usar <font face='Courier'>utf8.encode</font> com um BOM no "
    "início do arquivo, pra também evitar acentos errados ao abrir no Excel do Windows. A mensagem de "
    "erro da exportação, que antes era sempre genérica (\"Erro ao gerar exportação\", sem detalhe "
    "nenhum), agora mostra o motivo real devolvido pelo Supabase — ver seção 7, versão 10.",
    "<b>Resolvido na v11:</b> o link de acesso ao app (seção 1.3) ficou mais curto — o repositório no "
    "GitHub foi renomeado para <font face='Courier'>viajaaibolso-design.github.io</font>, o que faz o "
    "GitHub Pages servir o site direto na raiz, sem o sufixo <font face='Courier'>/viaja-ai-bolso/</font>. "
    "Mudança restrita à infraestrutura de deploy, sem alteração de código Dart, banco ou Edge Functions "
    "— ver seção 7, versão 11.",
    "<b>Pendente de validação com o orientador:</b> dentro do Agente de vIAgens completo (RF33–RF47), "
    "já foram implementados por decisão do usuário a entrevista prévia, o roteiro estimado, as "
    "sugestões de passagem/hospedagem/restaurante, o apoio a viagens de carro e, desde a v15, a "
    "orientação geral sobre documentação e vacinas (seção 3.4). Uma eventual evolução para preços "
    "reais de passagem/hospedagem e para exigências oficiais de visto/vacina consultadas em tempo "
    "real (em vez de estimativa da IA) ainda dependeria de validação com o orientador, por envolver "
    "contratar APIs pagas/oficiais.",
    "<b>Resolvido na v15:</b> duas pendências decididas pelo usuário. Primeiro, o modo roteiro do "
    "Agente de vIAgens (seção 3.4) passou a incluir uma seção de orientação geral sobre documentação "
    "e vacinas para o destino, sempre como estimativa da IA e recomendando confirmação em fonte "
    "oficial — mantendo a leitura automática de notas fiscais fora de escopo (removida na v8; o app "
    "continua apenas com o anexo manual de comprovante, RF22). Segundo, foi adicionada a exclusão de "
    "conta pelo próprio usuário (LGPD — direito de eliminação dos dados pessoais), em Perfil → "
    "Excluir conta: reautenticação por senha, dupla confirmação e uma nova Edge Function "
    "excluir-conta (com a service role key do Supabase) que apaga os arquivos do usuário no Storage "
    "e o usuário em auth.users — as tabelas profiles/viagens/despesas/conversas/mensagens já tinham "
    "\"on delete cascade\" para auth.users (schema.sql), então o resto dos dados é removido "
    "automaticamente pelo próprio banco — ver seção 7, versão 15.",
    "<b>Resolvido na v16:</b> execução do Documento de Testes Manuais da disciplina de Engenharia de "
    "Requisitos, Teste e Qualidade de Software contra o app publicado, com a correção no mesmo dia dos "
    "seis defeitos encontrados (DEF-01 a DEF-06): duplicidade de categorias sem restrição unique no "
    "banco, dashboard somando despesas de todas as viagens em vez de só a ativa, exportação de CSV "
    "rejeitada pelo Storage por causa de acentuação no nome do arquivo, ações de despesa/viagem sem "
    "tratamento de exceção, entrevista do Agente de vIAgens pré-preenchida com os dados da viagem "
    "errada, e resposta do modo roteiro cortada no meio por limite de tokens — ver seção 7, versão 16.",
    "<b>Resolvido na v17:</b> regra de senha (mín. 8 caracteres, letras e números) validada no próprio "
    "app no cadastro, acompanhando a mesma exigência já configurada no Supabase Auth, além da "
    "atualização dos textos da tela Sobre o app e dos Termos de Uso e Política de Privacidade — ver "
    "seção 7, versão 17.",
    "<b>Resolvido na v18:</b> resiliência do Agente de vIAgens contra erros reais observados em "
    "produção nos modelos do Gemini (DEF-07, DEF-09, DEF-10) — retry automático, modelo de fallback "
    "configurável e timeouts ajustados tanto na Edge Function quanto no app, depois de três incidentes "
    "distintos confirmados nos logs do Supabase: sobrecarga (503) do modelo recém-lançado, "
    "aposentadoria de modelos pelo Google, e sobrecarga simultânea do modelo principal e do fallback "
    "no modo roteiro — ver seção 7, versão 18.",
    "<b>Resolvido na v19:</b> correção de um erro de tipo que quebrava silenciosamente o build Flutter "
    "Web (nenhum commit chegava a ir ao ar), consolidação das 5 consultas do dashboard em 2 chamadas "
    "RPC para reduzir a latência de acessar o Supabase (hospedado nos EUA) a partir do Brasil (DEF-08), "
    "e exibição do nome da viagem ativa na seção de últimas despesas — ver seção 7, versão 19.",
    "<b>Resolvido na v20:</b> alerta não-bloqueante ao selecionar uma data no passado, restrição da "
    "data de uma despesa ao período da própria viagem, e bloqueio de valores negativos no campo de "
    "orçamento (cadastro de viagem e entrevista do Agente de vIAgens) — ver seção 7, versão 20.",
    "<b>Pendente do lado do usuário:</b> o assistente de IA (v5) só funciona de verdade depois que a "
    "Edge Function chat-ia for publicada no Supabase e o secret GEMINI_API_KEY estiver configurado com "
    "uma chave criada em aistudio.google.com — sem isso, a tela abre normalmente, mas a IA não "
    "responde. As Edge Functions extrair-nota e extrair-nota-qrcode (v6/v7), da função de leitura de "
    "nota fiscal removida na v8, deixaram de ser chamadas pelo app, mas continuam publicadas no painel "
    "do Supabase até serem excluídas manualmente por ali, se o usuário quiser liberar esse espaço.",
    "<b>Testado manualmente:</b> o Documento de Testes Manuais da disciplina de Engenharia de "
    "Requisitos, Teste e Qualidade de Software foi executado contra o app publicado, cobrindo cadastro, "
    "login, CRUD de viagens/despesas, dashboard, exportação e o Agente de vIAgens, e encontrou dez "
    "defeitos (DEF-01 a DEF-10), todos corrigidos (seção 7, versões 16, 18 e 19). Não há, até o "
    "momento, testes automatizados (unitários/widget) no projeto — a validação segue sendo manual.",
    "Por padrão, o Supabase exige confirmação de e-mail para novas contas — vale revisar essa "
    "configuração no painel do projeto (Authentication) para decidir se isso é desejável na demonstração.",
    "Tratamento de erros de rede ainda é genérico (mensagem fixa) na maior parte das telas, sem "
    "diferenciar tipos de erro — exceções feitas à conversão de câmbio, que já trata indisponibilidade "
    "da API separadamente (RNF17), e à exportação de despesas (RF23, v10), que agora mostra o erro real "
    "devolvido pelo Supabase em vez de uma mensagem fixa.",
    "RF23 (exportação) foi implementada em CSV, não em PDF — suficiente para abrir em Excel/Sheets, mas "
    "vale registrar essa escolha caso a banca pergunte especificamente por PDF.",
    "Não há persistência local (offline) dos dados de viagens/despesas — o app depende de conexão com "
    "o Supabase.",
    "Não há rotas nomeadas nem testes automatizados no projeto até o momento.",
])

story.append(PageBreak())

# =========================================================================
# 7. HISTÓRICO DE ALTERAÇÕES
# =========================================================================
h1("7. Histórico de Alterações")
body(
    "Esta seção registra, em ordem cronológica, as mudanças feitas no projeto a partir desta "
    "documentação — servindo como registro de evolução para a apresentação final."
)

with open(CHANGELOG_PATH, encoding="utf-8") as f:
    changelog = json.load(f)

for entry in changelog:
    block = [
        Paragraph(f"Versão {entry['versao']} — {entry['titulo']}", styles["ChangelogTitle"]),
        Paragraph(f"Data: {entry['data']}", styles["Small"]),
        Spacer(1, 3),
        Paragraph(entry["resumo"], styles["BodyText2"]),
    ]
    if entry.get("mudancas"):
        block.append(ListFlowable(
            [ListItem(Paragraph(m, styles["BulletText"]), leftIndent=6, bulletColor=PRIMARY)
             for m in entry["mudancas"]],
            bulletType="bullet", start="•", leftIndent=14, spaceBefore=2, spaceAfter=4,
        ))
    story.append(KeepTogether(block))
    story.append(Spacer(1, 10))

doc = SimpleDocTemplate(
    OUTPUT_PATH, pagesize=A4,
    topMargin=2.2 * cm, bottomMargin=2 * cm, leftMargin=2 * cm, rightMargin=2 * cm,
    title="Viajaí Bolso - Documentação Técnica e Funcional",
    author="Joel Cordeiro",
)


def add_footer(canvas, doc_):
    canvas.saveState()
    canvas.setFont("Helvetica", 8)
    canvas.setFillColor(TEXT_GREY)
    canvas.drawString(2 * cm, 1.2 * cm, "Viajaí Bolso — Documentação do Projeto")
    canvas.drawRightString(A4[0] - 2 * cm, 1.2 * cm, f"Página {doc_.page}")
    canvas.restoreState()


doc.build(story, onFirstPage=lambda c, d: None, onLaterPages=add_footer)
print(f"PDF gerado em: {OUTPUT_PATH}")
