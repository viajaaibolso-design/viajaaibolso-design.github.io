import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferência de layout do usuário para telas largas (abrindo o app
/// no navegador de um notebook/monitor): "compacta" (largura limitada,
/// parecida com a do celular -- evita que widgets de altura fixa, como
/// a foto da viagem, percam qualidade/cortem demais ao esticar) ou
/// "tela cheia" (o conteúdo ocupa a largura inteira da janela, como
/// era o comportamento padrão antes da v36).
///
/// É só uma preferência de aparência, guardada localmente no aparelho
/// (SharedPreferences -- no Flutter Web isso é o localStorage do
/// navegador, então cada navegador conta como um aparelho diferente,
/// igual ao device_id de SessaoService). Não depende de rede nem de
/// tabela no banco: é lida uma única vez na abertura do app
/// ([carregar], chamado no main() antes do runApp) e depois fica só em
/// memória num ValueNotifier -- trocar o modo em Configurações é
/// instantâneo (nenhuma tela refaz fetch por causa disso) e não pesa
/// no desempenho do app.
class LayoutPreferenceService {
  static const _chave = 'viaja_ai_tela_cheia';

  /// true = tela cheia (sem limite de largura); false = compacta
  /// (limitada a ResponsiveBody.larguraMaxima). Começa em `false`
  /// (compacta) até [carregar] rodar, pra nunca arriscar mostrar --
  /// mesmo que só por um instante -- a versão com fotos cortadas antes
  /// de saber qual é a preferência salva.
  static final ValueNotifier<bool> telaCheia = ValueNotifier<bool>(false);

  static Future<void> carregar() async {
    final prefs = await SharedPreferences.getInstance();
    telaCheia.value = prefs.getBool(_chave) ?? false;
  }

  static Future<void> definir(bool valor) async {
    telaCheia.value = valor;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_chave, valor);
  }
}
