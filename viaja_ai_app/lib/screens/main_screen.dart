import 'package:flutter/material.dart';
import '../constants.dart';
import '../widgets/responsive_body.dart';
import '../services/auth_service.dart';
import '../services/sessao_service.dart';
import 'dashboard_screen.dart';
import 'viagens_screen.dart';
import 'chat_screen.dart';
import 'perfil_screen.dart';
import 'login_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _indiceAtual = 0;
  bool _sessaoEncerrada = false;

  // v39: a aba "Despesas" separada deixou de existir -- agora as
  // despesas aparecem embutidas no perfil de cada viagem, aberto ao
  // tocar nela em "Viagens" (ver viagem_detalhe_screen.dart).
  final List<Widget> _telas = [
    const DashboardScreen(),
    const ViagensScreen(),
    const ChatScreen(),
    const PerfilScreen(),
  ];

  @override
  void initState() {
    super.initState();
    // Limite de aparelhos simultâneos (v8): enquanto o app estiver
    // aberto, "bate o ponto" periodicamente; se este aparelho for
    // derrubado (outro entrou e passou do limite), desloga sozinho.
    SessaoService.iniciarHeartbeat(_aoPerderSessao);
  }

  @override
  void dispose() {
    SessaoService.pararHeartbeat();
    super.dispose();
  }

  Future<void> _aoPerderSessao() async {
    if (_sessaoEncerrada || !mounted) return;
    _sessaoEncerrada = true;
    await AuthService().logoff();
    if (!mounted) return;
    // Mostra o aviso ANTES de navegar (e espera o usuário confirmar): um
    // SnackBar dado logo depois do pushAndRemoveUntil some junto com a
    // tela antiga assim que a transição termina, e o usuário nunca
    // chega a ver por que foi desconectado.
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Sessão encerrada'),
        content: const Text(
            'Sua sessão foi encerrada porque outro aparelho entrou nesta '
            'conta e o limite de aparelhos simultâneos foi atingido.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Entendi')),
        ],
      ),
    );
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ResponsiveBody(child: _telas[_indiceAtual]),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _indiceAtual,
        onTap: (i) => setState(() => _indiceAtual = i),
        selectedItemColor: kPrimaryColor,
        unselectedItemColor: kTextGrey,
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Início'),
          BottomNavigationBarItem(
              icon: Icon(Icons.luggage), label: 'Viagens'),
          BottomNavigationBarItem(
              icon: Icon(Icons.smart_toy_outlined), label: 'Agente'),
          BottomNavigationBarItem(
              icon: Icon(Icons.person), label: 'Perfil'),
        ],
      ),
    );
  }
}
