import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Controla o limite de aparelhos simultâneos por conta (1 no plano
/// gratuito, 2 no Premium — ver migracao_v8.sql).
///
/// Cada aparelho recebe um identificador único, gerado uma vez e salvo
/// localmente (SharedPreferences — no Flutter Web isso usa o
/// localStorage do navegador, então cada navegador/perfil conta como um
/// "aparelho" diferente). A cada login e periodicamente enquanto o app
/// está aberto, o aparelho "bate o ponto" no banco (registrar_sessao);
/// se um 3º aparelho tentar entrar numa conta Premium (ou um 2º no
/// plano gratuito), o mais antigo é derrubado automaticamente do lado
/// do banco. Este serviço então percebe isso no próximo "bate ponto" e
/// desloga o app local — ver [verificarSessaoAtiva].
class SessaoService {
  static const _chaveDeviceId = 'viaja_ai_device_id';
  static Timer? _heartbeat;

  final _client = Supabase.instance.client;

  Future<String> _obterOuCriarDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_chaveDeviceId);
    if (id == null) {
      // Identificador simples (não precisa ser criptograficamente
      // forte, só único por aparelho/navegador): timestamp + um sufixo
      // aleatório.
      final aleatorio = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
      id = 'dev_$aleatorio';
      await prefs.setString(_chaveDeviceId, id);
    }
    return id;
  }

  String _rotuloAparelho() {
    // O app hoje só é publicado como Flutter Web (ver documentação),
    // então um rótulo genérico já basta para o usuário reconhecer que
    // é "um navegador" na lista de aparelhos conectados.
    if (kIsWeb) return 'Navegador';
    return defaultTargetPlatform.name;
  }

  /// Registra/atualiza o aparelho atual como ativo. Chamar logo após o
  /// login e também ao retomar uma sessão salva (splash screen).
  Future<void> registrarSessaoAtual() async {
    try {
      final deviceId = await _obterOuCriarDeviceId();
      await _client.rpc('registrar_sessao', params: {
        'p_device_id': deviceId,
        'p_device_label': _rotuloAparelho(),
      });
    } catch (_) {
      // Tolerante a falha (ex.: migração v8 ainda não aplicada no banco,
      // ou sem conexão no momento) — o app continua funcionando
      // normalmente, só sem o controle de limite de aparelhos.
    }
  }

  /// true se a sessão deste aparelho ainda está entre as ativas no
  /// banco; false se foi derrubada (outro aparelho entrou e passou do
  /// limite) — nesse caso, quem chamar deve encerrar a sessão local.
  Future<bool> sessaoAindaAtiva() async {
    try {
      final deviceId = await _obterOuCriarDeviceId();
      final idUsuario = _client.auth.currentUser?.id;
      if (idUsuario == null) return true;
      final linhas = await _client
          .from('sessoes_ativas')
          .select('device_id')
          .eq('id_usuario', idUsuario)
          .eq('device_id', deviceId);
      return (linhas as List).isNotEmpty;
    } catch (_) {
      // Se a consulta falhar por qualquer motivo, não desloga o usuário
      // à toa — assume que a sessão continua válida.
      return true;
    }
  }

  Future<List<Map<String, dynamic>>> listarSessoesAtivas() async {
    final idUsuario = _client.auth.currentUser?.id;
    if (idUsuario == null) return [];
    final linhas = await _client
        .from('sessoes_ativas')
        .select('device_id, device_label, ultimo_acesso')
        .eq('id_usuario', idUsuario)
        .order('ultimo_acesso', ascending: false);
    return (linhas as List).cast<Map<String, dynamic>>();
  }

  Future<String> deviceIdAtual() => _obterOuCriarDeviceId();

  /// Inicia o "bate ponto" periódico (a cada 45s): atualiza o
  /// último-acesso deste aparelho e chama [aoPerderSessao] se, na volta,
  /// ele não estiver mais entre as sessões ativas — ou seja, foi
  /// derrubado porque outro aparelho entrou e passou do limite.
  static void iniciarHeartbeat(VoidCallback aoPerderSessao) {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 45), (_) async {
      final servico = SessaoService();
      await servico.registrarSessaoAtual();
      final ativa = await servico.sessaoAindaAtiva();
      if (!ativa) {
        aoPerderSessao();
      }
    });
  }

  static void pararHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = null;
  }
}
