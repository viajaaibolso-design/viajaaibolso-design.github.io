import 'package:flutter/material.dart';
import '../services/layout_preference_service.dart';

/// Envolve o conteúdo de uma tela para ele não esticar até a largura
/// inteira da janela em telas largas (ex.: abrindo o app no navegador de
/// um notebook) -- a menos que o usuário tenha escolhido o modo "tela
/// cheia" em Configurações (ver [LayoutPreferenceService]).
///
/// O app foi pensado pro layout mobile -- nessas telas largas, widgets
/// com altura fixa e largura "double.infinity" (como a foto da viagem no
/// card de "Minhas viagens") ficavam esticados horizontalmente até o
/// tamanho da janela, e o BoxFit.cover precisava ampliar a imagem bem
/// além da resolução original pra cobrir essa largura toda -- resultado:
/// perda visível de qualidade e a imagem cortando a maior parte do
/// conteúdo (sobra só uma faixa fina e ampliada da foto). Por isso o
/// padrão é a largura limitada abaixo.
///
/// Quem prefere o visual anterior (conteúdo esticado, "tela cheia")
/// pode escolher isso em Configurações -- nesse modo o card de foto em
/// viagens_screen.dart passa a usar uma altura proporcional
/// (AspectRatio) em vez de altura fixa, pra não reintroduzir o
/// corte/perda de qualidade mesmo esticado (o preview de foto em
/// nova_viagem_screen.dart já é um quadrado de tamanho fixo, então não
/// precisa dessa adaptação).
///
/// Em telas estreitas (celular) o comportamento é idêntico a antes nos
/// dois modos -- maxWidth só entra em jogo quando a tela é mais larga
/// que esse limite.
class ResponsiveBody extends StatelessWidget {
  final Widget child;

  /// Largura máxima do conteúdo no modo compacto -- próxima da largura
  /// "confortável" de um celular grande, suficiente pra manter o mesmo
  /// visual testado no mobile mesmo quando a janela é bem mais larga.
  static const double larguraMaxima = 480;

  const ResponsiveBody({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: LayoutPreferenceService.telaCheia,
      child: child,
      builder: (context, telaCheia, child) {
        if (telaCheia) return child!;
        // ColoredBox: telas abertas por cima do MainScreen (perfil da
        // viagem, nova viagem, configurações...) são envolvidas aqui por
        // inteiro (com AppBar), sem um Scaffold por fora -- sem essa cor,
        // as laterais fora da coluna central ficariam sem fundo. Usa a
        // mesma cor de fundo padrão do tema, igual às laterais do
        // MainScreen.
        return ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: larguraMaxima),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
