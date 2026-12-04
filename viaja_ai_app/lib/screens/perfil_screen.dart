import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import '../constants.dart';
import '../services/auth_service.dart';
import '../services/sessao_service.dart';
import '../utils/moedas.dart';
import 'login_screen.dart';
import 'configuracoes_screen.dart';
import 'sobre_screen.dart';
import 'suporte_screen.dart';

class PerfilScreen extends StatefulWidget {
  const PerfilScreen({super.key});

  @override
  State<PerfilScreen> createState() => _PerfilScreenState();
}

class _PerfilScreenState extends State<PerfilScreen> {
  String _nome = '';
  String _email = '';
  String? _fotoUrl;
  String _moedaPadrao = 'BRL';
  bool _premium = false;
  late final String _idUsuario;
  Uint8List? _fotoBytesLocal;
  bool _carregandoFoto = false;
  final _service = AuthService();

  @override
  void initState() {
    super.initState();
    _idUsuario = Supabase.instance.client.auth.currentUser!.id;
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final perfil = await _service.getPerfil(_idUsuario);
      setState(() {
        _nome = perfil.nome;
        _email = perfil.email;
        _fotoUrl = perfil.fotoUrl;
        _moedaPadrao = perfil.moedaPadrao;
        _premium = perfil.premium;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Erro ao carregar perfil'),
            backgroundColor: Colors.red));
      }
    }
  }

  Future<void> _selecionarFoto() async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 400,
        maxHeight: 400,
        imageQuality: 70,
      );
      if (pickedFile == null) return;

      final bytes = await pickedFile.readAsBytes();
      setState(() {
        _fotoBytesLocal = bytes;
        _carregandoFoto = true;
      });

      final url = await _service.uploadFotoPerfil(_idUsuario, bytes);
      await _service.atualizarPerfil(_idUsuario, _nome, _email, _moedaPadrao,
          fotoUrl: url);

      setState(() {
        _fotoUrl = url;
        _fotoBytesLocal = null;
        _carregandoFoto = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Foto atualizada!'),
            backgroundColor: Colors.green));
      }
    } catch (_) {
      setState(() => _carregandoFoto = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Erro ao selecionar foto'),
            backgroundColor: Colors.red));
      }
    }
  }

  String _formatarDataHora(String? iso) {
    if (iso == null) return '';
    final data = DateTime.tryParse(iso);
    if (data == null) return '';
    final local = data.toLocal();
    String dois(int n) => n.toString().padLeft(2, '0');
    return '${dois(local.day)}/${dois(local.month)} às ${dois(local.hour)}:${dois(local.minute)}';
  }

  /// Tela de gerenciamento do Premium (v8): liga/desliga (simulado, sem
  /// cobrança real — ver nota em migracao_v8.sql) e mostra os aparelhos
  /// conectados com a conta, já que o limite de aparelhos simultâneos
  /// (1 gratuito / 2 Premium) é o motivo mais concreto pra alguém notar
  /// a diferença entre os planos.
  Future<void> _abrirPremium() async {
    final deviceIdAtual = await SessaoService().deviceIdAtual();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('Premium'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!_premium) ...[
                    const Text(
                      'R\$ 12,90/mês',
                      style: TextStyle(
                        color: kAccentGold,
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Conta Premium'),
                    subtitle: Text(_premium
                        ? 'Ativo — uso ilimitado do Agente de vIAgens, '
                            'exportação em PDF, viagens compartilhadas, '
                            'apagar o histórico do Agente de vIAgens e '
                            'acesso em até 2 aparelhos simultâneos.'
                        : 'Gratuito — 1 aparelho por vez e limite mensal de '
                            'mensagens no Agente de vIAgens.'),
                    value: _premium,
                    activeColor: kAccentGold,
                    onChanged: (novoValor) async {
                      final ok =
                          await _service.definirPremium(_idUsuario, novoValor);
                      if (ok) {
                        setDialogState(() => _premium = novoValor);
                        setState(() => _premium = novoValor);
                      }
                    },
                  ),
                  const Divider(height: 24),
                  const Text('Aparelhos conectados',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    _premium
                        ? 'Até 2 aparelhos ao mesmo tempo. Entrar num 3º '
                            'desconecta automaticamente o mais antigo.'
                        : 'Só 1 aparelho por vez no plano gratuito. Entrar '
                            'em outro desconecta automaticamente este.',
                    style: const TextStyle(color: kTextGrey, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<List<Map<String, dynamic>>>(
                    future: SessaoService().listarSessoesAtivas(),
                    builder: (ctx, snap) {
                      if (!snap.hasData) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                              child: CircularProgressIndicator(
                                  color: kPrimaryColor)),
                        );
                      }
                      final sessoes = snap.data!;
                      if (sessoes.isEmpty) {
                        return const Text('Nenhum aparelho registrado ainda.',
                            style: TextStyle(color: kTextGrey));
                      }
                      return Column(
                        children: sessoes.map((s) {
                          final esteAparelho = s['device_id'] == deviceIdAtual;
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.devices,
                                color: kPrimaryColor),
                            title: Text(
                                (s['device_label'] as String?) ?? 'Aparelho'),
                            subtitle: Text(esteAparelho
                                ? 'Este aparelho · ativo em ${_formatarDataHora(s['ultimo_acesso'] as String?)}'
                                : 'Ativo em ${_formatarDataHora(s['ultimo_acesso'] as String?)}'),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Fechar')),
            ],
          );
        },
      ),
    );
  }

  Future<void> _logoff() async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sair da conta'),
        content: const Text('Deseja realmente sair?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sair', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmado == true) {
      await _service.logoff();
      if (mounted) {
        Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (_) => const LoginScreen()),
            (route) => false);
      }
    }
  }

  Future<void> _excluirConta() async {
    final primeiraConfirmacao = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir conta'),
        content: const Text(
            'Esta ação é irreversível. Todas as suas viagens, despesas, '
            'comprovantes e conversas com o Agente de vIAgens serão '
            'apagados permanentemente. Deseja continuar?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continuar',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (primeiraConfirmacao != true || !mounted) return;

    final senhaCtrl = TextEditingController();
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirme sua senha'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
                'Por segurança, digite sua senha atual para excluir a conta '
                'definitivamente.'),
            const SizedBox(height: 12),
            TextField(
              controller: senhaCtrl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Senha atual',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Excluir conta',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmado != true || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    final resultado = await _service.excluirConta(senhaCtrl.text);

    if (!mounted) return;
    Navigator.pop(context); // fecha o indicador de carregamento

    if (resultado['code'] == 200) {
      Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(resultado['mensagem'] ?? 'Erro ao excluir a conta'),
          backgroundColor: Colors.red));
    }
  }

  Future<void> _editarPerfil() async {
    final nomeCtrl = TextEditingController(text: _nome);
    final emailCtrl = TextEditingController(text: _email);

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Editar perfil'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nomeCtrl,
              decoration: InputDecoration(
                labelText: 'Nome',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: emailCtrl,
              decoration: InputDecoration(
                labelText: 'E-mail',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _service.atualizarPerfil(
                  _idUsuario, nomeCtrl.text, emailCtrl.text, _moedaPadrao);
              await _carregar();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Perfil atualizado!'),
                    backgroundColor: Colors.green));
              }
            },
            style:
                ElevatedButton.styleFrom(backgroundColor: kPrimaryColor),
            child: const Text('Salvar',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _alterarSenha() async {
    final atualCtrl = TextEditingController();
    final novaCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Alterar senha'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: atualCtrl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Senha atual',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: novaCtrl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Nova senha',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final resultado =
                  await _service.alterarSenha(atualCtrl.text, novaCtrl.text);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(resultado['mensagem'] ?? ''),
                    backgroundColor: resultado['code'] == 200
                        ? Colors.green
                        : Colors.red));
              }
            },
            style:
                ElevatedButton.styleFrom(backgroundColor: kPrimaryColor),
            child: const Text('Alterar',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _selecionarMoedaPadrao() async {
    final escolhida = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Moeda padrão',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: kMoedas.entries.map((e) {
                  return ListTile(
                    title: Text('${e.key} — ${e.value}'),
                    trailing: e.key == _moedaPadrao
                        ? const Icon(Icons.check, color: kPrimaryColor)
                        : null,
                    onTap: () => Navigator.pop(ctx, e.key),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
    if (escolhida == null || escolhida == _moedaPadrao) return;
    setState(() => _moedaPadrao = escolhida);
    final resultado = await _service.atualizarPerfil(
        _idUsuario, _nome, _email, escolhida);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(resultado['mensagem'] ?? 'Moeda padrão atualizada!'),
          backgroundColor:
              resultado['code'] == 200 ? Colors.green : Colors.red));
    }
  }

  ImageProvider? get _avatarImage {
    if (_fotoBytesLocal != null) return MemoryImage(_fotoBytesLocal!);
    if (_fotoUrl != null && _fotoUrl!.isNotEmpty) {
      return NetworkImage(_fotoUrl!);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        title: const Text('Meu perfil',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: kTextDark,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            // Avatar com botão de editar
            Center(
              child: Stack(
                children: [
                  GestureDetector(
                    onTap: _selecionarFoto,
                    child: CircleAvatar(
                      radius: 55,
                      backgroundColor: kPrimaryColor.withValues(alpha: 0.2),
                      backgroundImage: _avatarImage,
                      child: _avatarImage == null
                          ? const Icon(Icons.person,
                              size: 55, color: kPrimaryColor)
                          : null,
                    ),
                  ),
                  if (_carregandoFoto)
                    const Positioned.fill(
                      child: Center(
                        child: CircularProgressIndicator(
                            color: kPrimaryColor),
                      ),
                    ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: GestureDetector(
                      onTap: _selecionarFoto,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: kPrimaryColor,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.camera_alt,
                            color: Colors.white, size: 16),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(_nome,
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold)),
            Text(_email, style: const TextStyle(color: kTextGrey)),
            const SizedBox(height: 32),

            // Opções
            _OpcaoPerfil(
              icone: Icons.edit,
              titulo: 'Editar perfil',
              onTap: _editarPerfil,
            ),
            _OpcaoPerfil(
              icone: Icons.lock_outline,
              titulo: 'Alterar senha',
              onTap: _alterarSenha,
            ),
            _OpcaoPerfil(
              icone: Icons.attach_money,
              titulo: 'Moeda padrão',
              subtitulo:
                  '$_moedaPadrao - ${kMoedas[_moedaPadrao] ?? ''} (${simboloMoeda(_moedaPadrao)})',
              onTap: _selecionarMoedaPadrao,
            ),
            _OpcaoPerfil(
              icone: _premium ? Icons.workspace_premium : Icons.star_border,
              titulo: 'Premium',
              subtitulo: _premium ? 'Ativo' : 'Gratuito — toque para ativar',
              onTap: _abrirPremium,
            ),
            _OpcaoPerfil(
              icone: Icons.settings,
              titulo: 'Configurações',
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const ConfiguracoesScreen())),
            ),
            _OpcaoPerfil(
              icone: Icons.info_outline,
              titulo: 'Sobre o app',
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SobreScreen())),
            ),
            _OpcaoPerfil(
              icone: Icons.support_agent,
              titulo: 'Suporte',
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SuporteScreen())),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                onPressed: _logoff,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red,
                  side: const BorderSide(color: Colors.red),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Sair da conta',
                    style: TextStyle(fontSize: 16)),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: TextButton(
                onPressed: _excluirConta,
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('Excluir conta',
                    style: TextStyle(
                        fontSize: 14, decoration: TextDecoration.underline)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OpcaoPerfil extends StatelessWidget {
  final IconData icone;
  final String titulo;
  final String? subtitulo;
  final VoidCallback onTap;

  const _OpcaoPerfil({
    required this.icone,
    required this.titulo,
    this.subtitulo,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        leading: Icon(icone, color: kPrimaryColor),
        title: Text(titulo),
        subtitle: subtitulo != null ? Text(subtitulo!) : null,
        trailing: const Icon(Icons.chevron_right, color: kTextGrey),
        onTap: onTap,
      ),
    );
  }
}
