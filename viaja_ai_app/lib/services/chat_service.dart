import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/mensagem_chat.dart';

/// Agente de vIAgens (RF33–RF47).
///
/// O app NUNCA guarda nem chama a API de IA diretamente. Ele manda a
/// pergunta e o histórico recente para a Edge Function "chat-ia" do
/// Supabase, que é quem de fato conversa com o provedor de IA (Gemini,
/// da Google) usando uma chave guardada só no servidor. Isso é
/// necessário porque, diferente da anonKey do Supabase (pública por
/// design, protegida por RLS), a chave de API de IA é um segredo de
/// verdade — se ela estivesse aqui no app, qualquer pessoa poderia
/// extraí-la abrindo o DevTools na versão web.
class ChatService {
  final _client = Supabase.instance.client;

  String get _idUsuario => _client.auth.currentUser!.id;

  /// Limite mensal de mensagens/roteiros do Agente de vIAgens no plano
  /// gratuito (v8) — acima disso, só contas Premium continuam usando.
  /// Número escolhido arbitrariamente para este momento do TCC; dá pra
  /// ajustar sem mudar nada além desta constante.
  static const int limiteMensagensGratuito = 15;

  /// Exposto publicamente para a tela de chat decidir se o botão de
  /// apagar conversa (recurso Premium, v9) fica habilitado.
  Future<bool> isPremium() => _isPremium();

  Future<bool> _isPremium() async {
    try {
      final perfil = await _client
          .from('profiles')
          .select('premium')
          .eq('id', _idUsuario)
          .maybeSingle();
      return (perfil?['premium'] as bool?) ?? false;
    } catch (_) {
      // Se a coluna/consulta falhar (ex.: migração v8 não aplicada
      // ainda), trata como não-premium em vez de quebrar o chat.
      return false;
    }
  }

  /// Conta as mensagens enviadas pelo usuário (chat + roteiro) neste mês
  /// via RPC (migracao_v8.sql), pra aplicar o limite do plano gratuito.
  Future<int> _contarMensagensDoMes() async {
    try {
      final resultado = await _client.rpc('contar_mensagens_mes');
      return (resultado as num?)?.toInt() ?? 0;
    } catch (_) {
      // Tolerante a falha: se a função ainda não existir no banco, não
      // bloqueia ninguém por engano.
      return 0;
    }
  }

  /// Lança uma exceção com mensagem amigável se a conta gratuita já
  /// atingiu o limite mensal. Chamado antes de salvar uma nova pergunta
  /// (chat comum ou entrevista de planejamento).
  Future<void> _verificarLimiteGratuito() async {
    if (await _isPremium()) return;
    final usadas = await _contarMensagensDoMes();
    if (usadas >= limiteMensagensGratuito) {
      throw Exception(
          'Você atingiu o limite de $limiteMensagensGratuito mensagens do '
          'Agente de vIAgens este mês no plano gratuito. Assine o Premium '
          'em Perfil para uso ilimitado.');
    }
  }

  /// Retorna a conversa mais recente do usuário, criando uma nova se ele
  /// ainda não tiver nenhuma. Por enquanto o app trabalha com um único
  /// histórico contínuo por usuário (mais simples pra um app de viagem).
  Future<String> obterOuCriarConversa() async {
    final existentes = await _client
        .from('conversas')
        .select('id')
        .eq('user_id', _idUsuario)
        .order('created_at', ascending: false)
        .limit(1);
    if (existentes.isNotEmpty) {
      return existentes.first['id'] as String;
    }
    final nova = await _client
        .from('conversas')
        .insert({'user_id': _idUsuario, 'titulo': 'Assistente de viagem'})
        .select('id')
        .single();
    return nova['id'] as String;
  }

  /// Apaga a conversa atual e, em cascata (FK de mensagens.conversa_id
  /// com "on delete cascade"), todo o histórico de mensagens dela --
  /// recurso Premium (v9): dá pra "recomeçar do zero" sem carregar
  /// negociações/respostas antigas no histórico enviado pra IA.
  /// obterOuCriarConversa() cria uma conversa nova (vazia) na próxima
  /// chamada, já que não sobra nenhuma linha em "conversas" pra reusar.
  Future<void> excluirConversaAtual(String conversaId) async {
    if (!await _isPremium()) {
      throw Exception(
          'Apagar o histórico do Agente de vIAgens é exclusivo do plano '
          'Premium. Ative o Premium em Perfil para usar esse recurso.');
    }
    await _client.from('conversas').delete().eq('id', conversaId);
  }

  Future<List<MensagemChat>> listarMensagens(String conversaId) async {
    final data = await _client
        .from('mensagens')
        .select()
        .eq('conversa_id', conversaId)
        .order('created_at', ascending: true);
    return (data as List)
        .map((m) => MensagemChat.fromJson(m as Map<String, dynamic>))
        .toList();
  }

  Future<MensagemChat> _salvarMensagem(
      String conversaId, String papel, String conteudo) async {
    final salva = await _client
        .from('mensagens')
        .insert({
          'conversa_id': conversaId,
          'papel': papel,
          'conteudo': conteudo,
        })
        .select()
        .single();
    return MensagemChat.fromJson(salva);
  }

  /// Envia a pergunta do usuário, salva-a, aciona a Edge Function e
  /// devolve a mensagem do assistente já salva no histórico.
  ///
  /// [historico] deve conter as mensagens já exibidas na tela (sem
  /// incluir a nova pergunta). [contextoViagem] é um resumo opcional da
  /// viagem ativa (nome, orçamento, total gasto etc.) que ajuda a IA a
  /// responder com base nos dados reais do usuário.
  Future<MensagemChat> enviarMensagem({
    required String conversaId,
    required String mensagem,
    required List<MensagemChat> historico,
    Map<String, dynamic>? contextoViagem,
  }) async {
    await _verificarLimiteGratuito();
    await _salvarMensagem(conversaId, 'user', mensagem);

    // Manda só as últimas mensagens pra não deixar a requisição gigante
    // (e mais rápida na API do Gemini).
    final baseHistorico =
        historico.length > 20 ? historico.sublist(historico.length - 20) : historico;

    final corpo = <String, dynamic>{
      'mensagens': [
        ...baseHistorico.map((m) => {'papel': m.papel, 'conteudo': m.conteudo}),
        {'papel': 'user', 'conteudo': mensagem},
      ],
      if (contextoViagem != null) 'contextoViagem': contextoViagem,
    };

    // Sem timeout aqui, uma falha de rede ou lentidão no servidor deixava
    // o app esperando pra sempre, com o indicador de "digitando" preso na
    // tela — o usuário via isso como "trava e não faz nada". Agora, depois
    // de 65s sem resposta, cai no catch do chamador com uma mensagem
    // explicando o que houve, em vez de ficar carregando indefinidamente.
    // DEF-10: subiu de 45s pra 65s porque a Edge Function agora pode fazer
    // até 4 tentativas no Gemini (2 no modelo principal + 2 no fallback,
    // ver chat-ia/index.ts) antes de desistir, pra aguentar picos de alta
    // demanda que às vezes atingem os dois modelos na mesma requisição.
    final res = await _client.functions.invoke('chat-ia', body: corpo).timeout(
      const Duration(seconds: 65),
      onTimeout: () => throw Exception(
          'O assistente está demorando demais para responder. Tente novamente em instantes.'),
    );

    if (res.status != 200 || res.data == null || res.data['resposta'] == null) {
      final erro = (res.data is Map && res.data['erro'] != null)
          ? res.data['erro'] as String
          : 'Não foi possível falar com o assistente agora. Tente novamente.';
      throw Exception(erro);
    }

    final textoResposta = res.data['resposta'] as String;
    return _salvarMensagem(conversaId, 'assistant', textoResposta);
  }

  /// Monta o texto de resumo da entrevista de planejamento, salvo como a
  /// "pergunta" do usuário no histórico — assim o pedido de roteiro
  /// aparece no chat como uma mensagem normal, igual a qualquer outra.
  String resumirEntrevista(Map<String, dynamic> entrevista) {
    final partes = <String>[
      'Quero planejar uma viagem para ${entrevista['destino']}.'
    ];
    if (entrevista['dataInicio'] != null && entrevista['dataFim'] != null) {
      partes.add(
          'Período: ${entrevista['dataInicio']} a ${entrevista['dataFim']}.');
    }
    if (entrevista['orcamento'] != null &&
        entrevista['orcamento'].toString().isNotEmpty) {
      partes.add('Orçamento aproximado: ${entrevista['orcamento']}.');
    }
    if (entrevista['meioTransporte'] != null) {
      partes.add('Meio de transporte: ${entrevista['meioTransporte']}.');
    }
    if (entrevista['preferencias'] != null &&
        (entrevista['preferencias'] as String).trim().isNotEmpty) {
      partes.add('Preferências: ${entrevista['preferencias']}.');
    }
    partes.add(
        'Monte um roteiro com estimativa de custos e sugestões de passagem, '
        'hospedagem e restaurantes.');
    return partes.join(' ');
  }

  /// Planeja uma viagem nova a partir de uma entrevista (RF33–RF47,
  /// parcial): roteiro com estimativa de custos, sugestões de passagem/
  /// hospedagem/restaurante e, se o meio de transporte for carro, dicas
  /// de estrada. Documentação/vistos/vacinas não fazem parte deste
  /// recurso — seguem pendentes de validação com o orientador, como o
  /// resto do Agente de vIAgens completo.
  ///
  /// Como no chat comum, o app nunca fala direto com o Gemini: tudo
  /// passa pela mesma Edge Function chat-ia, só que com modo:'roteiro'.
  Future<MensagemChat> planejarViagem({
    required String conversaId,
    required Map<String, dynamic> entrevista,
  }) async {
    await _verificarLimiteGratuito();
    final resumo = resumirEntrevista(entrevista);
    await _salvarMensagem(conversaId, 'user', resumo);

    final corpo = <String, dynamic>{
      'modo': 'roteiro',
      'entrevista': entrevista,
      'mensagens': [
        {'papel': 'user', 'conteudo': resumo},
      ],
    };

    // Mesmo motivo do timeout em enviarMensagem() acima, com um limite um
    // pouco maior (75s) porque o roteiro pede uma resposta bem mais longa
    // da IA (maxOutputTokens maior na Edge Function) e naturalmente demora
    // mais que uma pergunta de chat comum — DEF-10 aplica o mesmo motivo do
    // retry extra do fallback aqui também.
    final res = await _client.functions.invoke('chat-ia', body: corpo).timeout(
      const Duration(seconds: 75),
      onTimeout: () => throw Exception(
          'Gerar o roteiro está demorando demais. Tente novamente em instantes.'),
    );

    if (res.status != 200 || res.data == null || res.data['resposta'] == null) {
      final erro = (res.data is Map && res.data['erro'] != null)
          ? res.data['erro'] as String
          : 'Não foi possível gerar o roteiro agora. Tente novamente.';
      throw Exception(erro);
    }

    final textoResposta = res.data['resposta'] as String;
    return _salvarMensagem(conversaId, 'assistant', textoResposta);
  }
}
