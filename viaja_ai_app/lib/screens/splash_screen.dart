import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants.dart';
import '../services/sessao_service.dart';
import 'login_screen.dart';
import 'main_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _verificarLogin();
  }

  Future<void> _verificarLogin() async {
    await Future.delayed(const Duration(seconds: 2));
    // O Supabase Auth já mantém a sessão salva localmente entre aberturas
    // do app — não precisamos mais checar nada no SharedPreferences.
    final sessao = Supabase.instance.client.auth.currentSession;

    if (sessao != null) {
      // Não bloqueia a navegação esperando essa chamada — "bate o
      // ponto" deste aparelho em segundo plano (ver SessaoService).
      SessaoService().registrarSessaoAtual();
    }

    if (mounted) {
      if (sessao != null) {
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const MainScreen()));
      } else {
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kPrimaryColor,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Logo (v10): o ícone já traz o nome do app embutido na
            // arte, então não repetimos "Viajaí"/"Bolso" como texto
            // separado aqui embaixo.
            ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Image.asset(
                'assets/images/logo_icon.png',
                width: 140,
                height: 140,
              ),
            ),
            const SizedBox(height: 40),
            const Text(
              'Controle seus gastos\nem cada viagem',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 16),
            ),
            const SizedBox(height: 60),
            const CircularProgressIndicator(color: Colors.white),
          ],
        ),
      ),
    );
  }
}
