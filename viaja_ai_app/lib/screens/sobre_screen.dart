import 'package:flutter/material.dart';
import '../constants.dart';
import '../widgets/responsive_body.dart';
import 'termos_screen.dart';

/// RF31 — Tela "Sobre o app".
class SobreScreen extends StatelessWidget {
  const SobreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveBody(
      child: Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        title: const Text('Sobre o app',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: kTextDark,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(
            child: Column(
              children: [
                // Logo (v10): ícone de verdade do app, no lugar do
                // círculo genérico com ícone de avião.
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.asset(
                    'assets/images/logo_icon.png',
                    width: 84,
                    height: 84,
                  ),
                ),
                const SizedBox(height: 14),
                const Text('ViajAí Bolso',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: kPrimaryColor)),
                const SizedBox(height: 4),
                const Text('Versão 1.0.0',
                    style: TextStyle(color: kTextGrey, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(height: 28),
          const Text(
            'O ViajAí Bolso ajuda você a viajar com tranquilidade e sem estourar o '
            'orçamento. Cadastre suas viagens, defina quanto pretende gastar e '
            'registre cada despesa por categoria, como hospedagem, alimentação, '
            'transporte e passeios. Acompanhe em gráficos simples o quanto já foi '
            'gasto e o quanto ainda resta, tudo em um só lugar.',
            style: TextStyle(fontSize: 14, height: 1.6, color: kTextDark),
          ),
          const SizedBox(height: 16),
          const Text(
            'Com o Agente de vIAgens, você tira dúvidas sobre destinos e recebe '
            'roteiros personalizados, e com a conversão de câmbio vê seus gastos '
            'também na moeda local, seja no Brasil ou no exterior.',
            style: TextStyle(fontSize: 14, height: 1.6, color: kTextDark),
          ),
          const SizedBox(height: 28),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              leading: const Icon(Icons.description_outlined,
                  color: kPrimaryColor),
              title: const Text('Termos de Uso e Privacidade'),
              trailing: const Icon(Icons.chevron_right, color: kTextGrey),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const TermosScreen())),
            ),
          ),
        ],
      ),
    ),
    );
  }
}
