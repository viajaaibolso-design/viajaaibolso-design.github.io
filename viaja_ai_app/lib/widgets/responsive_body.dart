import 'package:flutter/material.dart';

/// Envolve o conteúdo de uma tela para ele não esticar até a largura
/// inteira da janela em telas largas (ex.: abrindo o app no navegador de
/// um notebook).
///
/// O app foi pensado pro layout mobile -- nessas telas largas, widgets
/// com altura fixa e largura "double.infinity" (como a foto da viagem no
/// card de "Minhas viagens") ficavam esticados horizontalmente até o
/// tamanho da janela, e o BoxFit.cover precisava ampliar a imagem bem
/// além da resolução original pra cobrir essa largura toda -- resultado:
/// perda visível de qualidade e a imagem cortando a maior parte do
/// conteúdo (sobra só uma faixa fina e ampliada da foto).
///
/// Em telas estreitas (celular) o comportamento é idêntico a antes --
/// maxWidth só entra em jogo quando a tela é mais larga que esse limite.
class ResponsiveBody extends StatelessWidget {
  final Widget child;

  /// Largura máxima do conteúdo -- próxima da largura "confortável" de
  /// um celular grande, suficiente pra manter o mesmo visual testado no
  /// mobile mesmo quando a janela é bem mais larga.
  static const double larguraMaxima = 480;

  const ResponsiveBody({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: larguraMaxima),
        child: child,
      ),
    );
  }
}
