import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/viagem.dart';
import '../models/despesa.dart';

/// CRUD de viagens direto no Postgres do Supabase. A segurança (cada
/// usuário só vê/edita as próprias viagens) é garantida pelas políticas
/// de RLS definidas em supabase/schema.sql — não precisa ser reforçada
/// aqui no client.
class ViagemService {
  final _client = Supabase.instance.client;

  /// Lista as viagens do usuário — desde a v8, isso inclui tanto as
  /// próprias viagens quanto as viagens compartilhadas em que ele foi
  /// adicionado como membro (recurso Premium). Por isso o filtro
  /// "eq('user_id', idUsuario)" foi removido: quem decide o que cada
  /// usuário pode ver aqui já são as políticas de RLS de viagens
  /// (dono vê tudo; membro vê só as viagens em que foi convidado — ver
  /// migracao_v8.sql), não o filtro no client.
  Future<List<Viagem>> listar(String idUsuario) async {
    final data = await _client
        .from('viagens_resumo')
        .select()
        .order('data_inicio', ascending: false);
    return (data as List)
        .map((e) => Viagem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Convida outra pessoa (pelo e-mail) para uma viagem compartilhada —
  /// recurso Premium (v8). A busca do usuário pelo e-mail e a checagem
  /// de dono/premium acontecem na Edge Function "convidar-viagem", não
  /// aqui (ver nota no arquivo da função).
  Future<Map<String, dynamic>> convidarParaViagem(
      String idViagem, String email) async {
    try {
      final resposta = await _client.functions.invoke(
        'convidar-viagem',
        body: {'idViagem': idViagem, 'email': email},
      );
      final dados = resposta.data;
      if (dados is Map && dados['erro'] != null) {
        return {'code': 400, 'mensagem': dados['erro'].toString()};
      }
      return {
        'code': 200,
        'mensagem': 'Convite enviado! ${dados is Map ? dados['email'] ?? '' : ''} '
                'já pode ver e registrar despesas nesta viagem.'
      };
    } catch (_) {
      return {
        'code': 500,
        'mensagem': 'Não foi possível enviar o convite agora. Tente novamente.'
      };
    }
  }

  /// Lista quem já tem acesso a uma viagem compartilhada (além do dono).
  Future<List<Map<String, dynamic>>> listarMembros(String idViagem) async {
    final data = await _client
        .from('viagem_membros')
        .select('email, convidado_em')
        .eq('id_viagem', idViagem)
        .order('convidado_em');
    return (data as List).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> cadastrar(Map<String, dynamic> dados) async {
    try {
      await _client.from('viagens').insert(dados);
      return {'code': 200};
    } catch (e) {
      // DEF (v9): antes devolvia uma mensagem genérica sem nenhum
      // detalhe, e a tela de cadastro nem chegava a mostrar essa
      // mensagem pra ninguém (ver nova_viagem_screen.dart) -- a viagem
      // simplesmente "sumia" sem explicação. Agora inclui o motivo real
      // (ex.: RLS, coluna obrigatória faltando) pra facilitar diagnóstico.
      return {
        'code': 500,
        'mensagem':
            'Erro ao salvar viagem: ${e.toString().replaceFirst('Exception: ', '')}'
      };
    }
  }

  Future<Map<String, dynamic>> atualizar(Map<String, dynamic> dados) async {
    try {
      final payload = Map<String, dynamic>.from(dados);
      final id = payload.remove('id_viagem');
      await _client.from('viagens').update(payload).eq('id', id);
      return {'code': 200};
    } catch (e) {
      return {
        'code': 500,
        'mensagem':
            'Erro ao atualizar viagem: ${e.toString().replaceFirst('Exception: ', '')}'
      };
    }
  }

  Future<void> remover(String idViagem) async {
    await _client.from('viagens').delete().eq('id', idViagem);
  }

  /// RF14 — define manualmente qual viagem é a "ativa" exibida no
  /// dashboard. Passar null volta ao comportamento automático (viagem em
  /// andamento pela data -- nenhuma viagem em andamento = nenhuma viagem
  /// ativa). Essa mesma função é chamada automaticamente pelo
  /// DashboardService quando a viagem escolhida manualmente sai do
  /// período (ver getDashboard).
  ///
  /// Retorna true se conseguiu salvar. Se a migração v4 (coluna
  /// viagem_ativa_id em profiles) ainda não tiver sido aplicada no banco,
  /// retorna false em vez de lançar exceção.
  Future<bool> definirViagemAtiva(String idUsuario, String? idViagem) async {
    try {
      await _client
          .from('profiles')
          .update({'viagem_ativa_id': idViagem}).eq('id', idUsuario);
      return true;
    } catch (_) {
      return false;
    }
  }
}

class DespesaService {
  final _client = Supabase.instance.client;

  Future<List<Despesa>> listar(String idViagem) async {
    final data = await _client
        .from('despesas')
        .select('*, categorias(nome, icone)')
        .eq('viagem_id', idViagem)
        .order('data', ascending: false);
    return (data as List)
        .map((e) => Despesa.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<Categoria>> listarCategorias() async {
    final data = await _client.from('categorias').select().order('nome');
    return (data as List)
        .map((e) => Categoria.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> cadastrar(Map<String, dynamic> dados) async {
    try {
      await _client.from('despesas').insert(dados);
      return {'code': 200};
    } catch (_) {
      return {'code': 500, 'mensagem': 'Erro ao salvar despesa'};
    }
  }

  Future<Map<String, dynamic>> atualizar(Map<String, dynamic> dados) async {
    try {
      final payload = Map<String, dynamic>.from(dados);
      final id = payload.remove('id_despesa');
      await _client.from('despesas').update(payload).eq('id', id);
      return {'code': 200};
    } catch (_) {
      return {'code': 500, 'mensagem': 'Erro ao atualizar despesa'};
    }
  }

  Future<void> remover(String idDespesa) async {
    await _client.from('despesas').delete().eq('id', idDespesa);
  }
}

class DashboardService {
  final _client = Supabase.instance.client;

  String _hojeIso() {
    final hoje = DateTime.now();
    return '${hoje.year.toString().padLeft(4, '0')}-'
        '${hoje.month.toString().padLeft(2, '0')}-'
        '${hoje.day.toString().padLeft(2, '0')}';
  }

  /// Monta, a partir de 2 chamadas RPC (migracao_v7.sql), o mesmo
  /// formato de resposta que o backend antigo devolvia em
  /// GET /dashboard/:id — assim a DashboardScreen não precisa mudar.
  ///
  /// DEF-02: as despesas (gasto de hoje, maior gasto e últimas despesas)
  /// são sempre filtradas pela viagem ativa — sem esse filtro, somariam
  /// despesas de TODAS as viagens do usuário (possivelmente em moedas
  /// locais diferentes) e exibiriam o total com o rótulo da moeda da
  /// viagem ativa, como se fosse tudo na mesma moeda. Por isso a viagem
  /// ativa é resolvida ANTES da 2ª chamada.
  ///
  /// DEF-08: antes esse método fazia até 5 consultas HTTP separadas
  /// (perfil, viagens, gasto de hoje, maior gasto, últimas despesas).
  /// Cada uma paga o custo de ida e volta até o servidor do Supabase —
  /// com o banco hospedado nos EUA, isso é bem perceptível para quem
  /// acessa do Brasil. As funções dashboard_fase1/dashboard_fase2 (ver
  /// migracao_v7.sql) fazem o mesmo trabalho dentro do banco e devolvem
  /// tudo em 1 chamada cada, reduzindo de 5 idas ao banco para 2.
  Future<Map<String, dynamic>> getDashboard(String idUsuario) async {
    final hojeStr = _hojeIso();

    Map<String, dynamic> fase1;
    try {
      final resposta = await _client.rpc('dashboard_fase1', params: {
        'p_user_id': idUsuario,
      });
      fase1 = resposta as Map<String, dynamic>;
    } catch (_) {
      // Tolerante a falha: se a função ainda não existir no banco
      // (migracao_v7 não aplicada) ou a chamada falhar por qualquer
      // motivo, o dashboard aparece vazio em vez de quebrar a tela.
      fase1 = const {'viagem_ativa_id': null, 'viagens': []};
    }

    final viagemAtivaId = fase1['viagem_ativa_id'] as String?;
    final viagens = (fase1['viagens'] as List?) ?? const [];

    bool dentroDoPeriodo(Map v) {
      final inicio = v['data_inicio'] as String? ?? '';
      final fim = v['data_fim'] as String? ?? '';
      if (inicio.isEmpty || fim.isEmpty) return false;
      return inicio.compareTo(hojeStr) <= 0 && fim.compareTo(hojeStr) >= 0;
    }

    Map<String, dynamic>? viagemAtiva;

    // RF14 + desativação automática: se o usuário escolheu manualmente
    // uma viagem ativa, ela tem prioridade -- mas só enquanto a data de
    // hoje ainda estiver dentro do período da viagem (data_inicio até
    // data_fim). Se a viagem escolhida já terminou ou ainda nem começou,
    // ela é desativada automaticamente (limpa viagem_ativa_id no perfil)
    // e a detecção abaixo decide se outra viagem está em andamento.
    if (viagemAtivaId != null) {
      Map<String, dynamic>? escolhida;
      for (final v in viagens) {
        if (v['id'] == viagemAtivaId) {
          escolhida = v as Map<String, dynamic>;
          break;
        }
      }
      if (escolhida != null && dentroDoPeriodo(escolhida)) {
        viagemAtiva = escolhida;
      } else if (escolhida != null) {
        try {
          await _client
              .from('profiles')
              .update({'viagem_ativa_id': null}).eq('id', idUsuario);
        } catch (_) {
          // Tolerante a falha: mesmo se não conseguir salvar a
          // desativação agora, o dashboard desta carga já ignora a
          // viagem fora do período abaixo.
        }
      }
    }

    // Detecção automática: a viagem cujo período (data_inicio até
    // data_fim) inclui hoje. Viagens que já terminaram ou que ainda não
    // começaram NÃO contam como ativas -- se nenhuma viagem estiver em
    // andamento, não há viagem ativa (a tela mostra "nenhuma viagem
    // ativa" em vez de cair numa viagem qualquer, como acontecia antes).
    if (viagemAtiva == null) {
      for (final v in viagens) {
        if (dentroDoPeriodo(v)) {
          viagemAtiva = v as Map<String, dynamic>;
          break;
        }
      }
    }
    final idViagemAtiva = viagemAtiva?['id'] as String?;

    double totalHoje = 0;
    int qtdHoje = 0;
    Map<String, dynamic>? maiorGasto;
    List ultimasFormatadas = const [];

    if (idViagemAtiva != null) {
      Map<String, dynamic> fase2;
      try {
        final resposta = await _client.rpc('dashboard_fase2', params: {
          'p_viagem_id': idViagemAtiva,
          'p_hoje': hojeStr,
        });
        fase2 = resposta as Map<String, dynamic>;
      } catch (_) {
        fase2 = const {
          'despesas_hoje': [],
          'maior_gasto': null,
          'ultimas_despesas': [],
        };
      }

      final despesasHoje = (fase2['despesas_hoje'] as List?) ?? const [];
      for (final d in despesasHoje) {
        totalHoje += (d['valor'] as num).toDouble();
      }
      qtdHoje = despesasHoje.length;

      final mg = fase2['maior_gasto'] as Map<String, dynamic>?;
      if (mg != null && mg['valor'] != null) {
        maiorGasto = {'valor': mg['valor'], 'categoria': mg['categoria']};
      }

      ultimasFormatadas = (fase2['ultimas_despesas'] as List?) ?? const [];
    }

    return {
      'viagem_ativa': viagemAtiva,
      'gastos_hoje': {'total': totalHoje, 'quantidade': qtdHoje},
      'maior_gasto': maiorGasto,
      'ultimas_despesas': ultimasFormatadas,
    };
  }
}
