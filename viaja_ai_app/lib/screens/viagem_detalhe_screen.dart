import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import '../constants.dart';
import '../models/despesa.dart';
import '../models/viagem.dart';
import '../services/auth_service.dart';
import '../services/viagem_service.dart';
import '../services/storage_service.dart';
import '../services/layout_preference_service.dart';
import '../widgets/responsive_body.dart';
import '../utils/moedas.dart';
import '../utils/moeda_formatter.dart';
import '../utils/exportacao.dart';
import 'nova_viagem_screen.dart';

/// Perfil da viagem (v39): antes, tocar numa viagem em "Minhas viagens"
/// não fazia nada, e as despesas viviam numa aba própria no menu
/// inferior com um seletor pra escolher qual viagem olhar. Agora tocar
/// na viagem abre o perfil dela aqui -- com as despesas já filtradas
/// pra essa viagem, sem precisar escolher de novo (ver
/// viagens_screen.dart). A aba "Despesas" separada deixou de existir
/// (ver main_screen.dart e dashboard_screen.dart).
class ViagemDetalheScreen extends StatefulWidget {
  final Viagem viagem;

  const ViagemDetalheScreen({super.key, required this.viagem});

  @override
  State<ViagemDetalheScreen> createState() => _ViagemDetalheScreenState();
}

class _ViagemDetalheScreenState extends State<ViagemDetalheScreen> {
  late Viagem _viagem;
  late final String _idUsuario;
  String? _viagemAtivaId;
  bool _premium = false;
  bool _souDono = false;

  List<Despesa> _despesas = [];
  List<Categoria> _categorias = [];
  String _filtroCategoria = 'Todas';

  bool _loading = true;
  bool _exportando = false;

  @override
  void initState() {
    super.initState();
    _viagem = widget.viagem;
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _loading = true);
    _idUsuario = Supabase.instance.client.auth.currentUser!.id;
    try {
      final perfil = await AuthService().getPerfil(_idUsuario);
      final categorias = await DespesaService().listarCategorias();
      setState(() {
        _viagemAtivaId = perfil.viagemAtivaId;
        _premium = perfil.premium;
        _souDono = _viagem.idUsuario == _idUsuario;
        _categorias = categorias;
        _loading = false;
      });
      await _carregarDespesas();
    } catch (_) {
      setState(() => _loading = false);
    }
  }

  Future<void> _carregarDespesas() async {
    if (_viagem.idViagem == null) return;
    try {
      final despesas = await DespesaService().listar(_viagem.idViagem!);
      if (mounted) setState(() => _despesas = despesas);
    } catch (_) {}
  }

  /// Atualiza o cabeçalho (gasto total, % do orçamento) depois de
  /// adicionar/editar/remover uma despesa, ou de editar a viagem --
  /// esses totais são calculados no banco (view "viagens_resumo"), não
  /// no app, então precisam ser buscados de novo em vez de só recalcular
  /// localmente.
  Future<void> _recarregarViagem() async {
    try {
      final lista = await ViagemService().listar(_idUsuario);
      final encontrada =
          lista.where((v) => v.idViagem == _viagem.idViagem).toList();
      if (encontrada.isEmpty) {
        // A viagem não existe mais (removida por outro aparelho/pessoa
        // com quem foi compartilhada) -- fecha a tela em vez de mostrar
        // dados velhos de uma viagem que já era.
        if (mounted) Navigator.pop(context, true);
        return;
      }
      if (mounted) setState(() => _viagem = encontrada.first);
    } catch (_) {}
  }

  // ---------------------------------------------------------------
  // Ações da viagem (favoritar, convidar, editar, remover) -- mesma
  // lógica de viagens_screen.dart, só que operando em "_viagem" em vez
  // de um item de lista.
  // ---------------------------------------------------------------

  Future<void> _definirComoAtiva() async {
    final novaAtiva =
        _viagemAtivaId == _viagem.idViagem ? null : _viagem.idViagem;
    final anterior = _viagemAtivaId;
    setState(() => _viagemAtivaId = novaAtiva);
    final ok = await ViagemService().definirViagemAtiva(_idUsuario, novaAtiva);
    if (!mounted) return;
    if (!ok) {
      setState(() => _viagemAtivaId = anterior);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Não foi possível salvar: rode a migração v4 no Supabase (ver documentação)'),
        backgroundColor: Colors.red,
      ));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(novaAtiva != null
          ? '"${_viagem.nome}" definida como viagem ativa no dashboard'
          : 'Viagem ativa voltou a ser escolhida automaticamente'),
      backgroundColor: kPrimaryColor,
    ));
  }

  Future<void> _convidar() async {
    if (!_premium) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Recurso Premium'),
          content: const Text(
              'Viagens compartilhadas são exclusivas do plano Premium. '
              'Ative o Premium em Perfil para convidar outras pessoas.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Entendi')),
          ],
        ),
      );
      return;
    }

    final emailCtrl = TextEditingController();
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Convidar para "${_viagem.nome}"'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'A pessoa precisa já ter uma conta no Viajaí Bolso. Ela '
                'passa a ver e registrar despesas nesta viagem.'),
            const SizedBox(height: 12),
            TextField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: 'E-mail da pessoa',
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Convidar'),
          ),
        ],
      ),
    );
    if (confirmar != true || emailCtrl.text.trim().isEmpty) return;
    if (!mounted) return;

    final resultado = await ViagemService()
        .convidarParaViagem(_viagem.idViagem!, emailCtrl.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(resultado['mensagem'] ?? ''),
      backgroundColor: resultado['code'] == 200 ? kPrimaryColor : Colors.red,
    ));
  }

  Future<void> _editar() async {
    await Navigator.push<String?>(context,
        MaterialPageRoute(builder: (_) => NovaViagemScreen(viagem: _viagem)));
    await _recarregarViagem();
  }

  Future<void> _confirmarRemocaoViagem() async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover Viagem'),
        content: Text(
            'Deseja remover "${_viagem.nome}"? Todas as despesas serão removidas.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child:
                const Text('Remover', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmado != true) return;
    try {
      await ViagemService().remover(_viagem.idViagem!);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Não foi possível remover a viagem agora: ${e.toString().replaceFirst('Exception: ', '')}'),
            backgroundColor: Colors.red));
      }
    }
  }

  // ---------------------------------------------------------------
  // Foto da viagem -- mesma lógica de viagens_screen.dart (AspectRatio
  // no modo "tela cheia" pra não ampliar/cortar a foto além da
  // resolução original; altura fixa no modo compacto).
  // ---------------------------------------------------------------

  Widget _buildFotoViagem() {
    final conteudo = _viagem.fotoUrl != null && _viagem.fotoUrl!.isNotEmpty
        ? Image.network(
            _viagem.fotoUrl!,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _placeholderFoto(),
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return Center(
                child: CircularProgressIndicator(
                  color: kPrimaryColor,
                  value: progress.expectedTotalBytes != null
                      ? progress.cumulativeBytesLoaded /
                          progress.expectedTotalBytes!
                      : null,
                ),
              );
            },
          )
        : _placeholderFoto();

    if (LayoutPreferenceService.telaCheia.value) {
      return AspectRatio(aspectRatio: 16 / 9, child: conteudo);
    }
    return SizedBox(height: 180, width: double.infinity, child: conteudo);
  }

  Widget _placeholderFoto() {
    return Container(
      decoration: BoxDecoration(color: kPrimaryColor.withValues(alpha: 0.15)),
      child: const Center(
        child: Icon(Icons.flight_takeoff, size: 60, color: kPrimaryColor),
      ),
    );
  }

  // ---------------------------------------------------------------
  // Despesas da viagem -- mesma lógica de despesas_screen.dart, só que
  // sem o seletor de viagem (já fixada em "_viagem").
  // ---------------------------------------------------------------

  IconData _iconeCategoria(String? icone) {
    switch (icone) {
      case 'restaurant':
        return Icons.restaurant;
      case 'directions_car':
        return Icons.directions_car;
      case 'hotel':
        return Icons.hotel;
      case 'attractions':
        return Icons.attractions;
      case 'shopping_bag':
        return Icons.shopping_bag;
      case 'medical_services':
        return Icons.medical_services;
      case 'category':
        return Icons.category;
      case 'card_giftcard':
        return Icons.card_giftcard;
      default:
        return Icons.more_horiz;
    }
  }

  List<Despesa> get _despesasFiltradas {
    if (_filtroCategoria == 'Todas') return _despesas;
    return _despesas.where((d) => d.categoria == _filtroCategoria).toList();
  }

  double get _totalFiltrado =>
      _despesasFiltradas.fold(0, (soma, d) => soma + d.valor);

  String get _moedaAtual => _viagem.moedaLocal;

  Future<void> _exportar() async {
    if (_despesasFiltradas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não há despesas para exportar'),
          backgroundColor: Colors.red));
      return;
    }
    setState(() => _exportando = true);
    try {
      final csv = gerarCsvDespesas(_despesasFiltradas, _moedaAtual);
      final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);
      final nomeViagem = sanitizarNomeArquivo(_viagem.nome);
      final caminho =
          '$_idUsuario/exportacoes/despesas_${nomeViagem}_${DateTime.now().millisecondsSinceEpoch}.csv';
      final url = await StorageService()
          .upload(caminho, bytes, contentType: 'text/csv');
      setState(() => _exportando = false);
      if (mounted) _mostrarLinkExportacao(url);
    } catch (e) {
      // ignore: avoid_print
      print('Erro ao exportar despesas: $e');
      setState(() => _exportando = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Erro ao gerar exportação: ${e.toString().replaceFirst('Exception: ', '')}'),
            backgroundColor: Colors.red));
      }
    }
  }

  Future<void> _exportarXlsx() async {
    if (_despesasFiltradas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não há despesas para exportar'),
          backgroundColor: Colors.red));
      return;
    }
    setState(() => _exportando = true);
    try {
      final bytes = gerarXlsxDespesas(_despesasFiltradas, _moedaAtual);
      final nomeViagem = sanitizarNomeArquivo(_viagem.nome);
      final caminho =
          '$_idUsuario/exportacoes/despesas_${nomeViagem}_${DateTime.now().millisecondsSinceEpoch}.xlsx';
      final url = await StorageService().upload(
        caminho,
        bytes,
        contentType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      setState(() => _exportando = false);
      if (mounted) _mostrarLinkExportacao(url);
    } catch (e) {
      // ignore: avoid_print
      print('Erro ao exportar despesas em Excel: $e');
      setState(() => _exportando = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Erro ao gerar exportação: ${e.toString().replaceFirst('Exception: ', '')}'),
            backgroundColor: Colors.red));
      }
    }
  }

  Future<void> _exportarPdf() async {
    if (!_premium) {
      _mostrarUpsellPremium();
      return;
    }
    if (_despesasFiltradas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não há despesas para exportar'),
          backgroundColor: Colors.red));
      return;
    }
    setState(() => _exportando = true);
    try {
      final bytes = await gerarPdfDespesas(
        _despesasFiltradas,
        _moedaAtual,
        nomeViagem: _viagem.nome,
      );
      final nomeViagem = sanitizarNomeArquivo(_viagem.nome);
      final caminho =
          '$_idUsuario/exportacoes/despesas_${nomeViagem}_${DateTime.now().millisecondsSinceEpoch}.pdf';
      final url = await StorageService()
          .upload(caminho, bytes, contentType: 'application/pdf');
      setState(() => _exportando = false);
      if (mounted) _mostrarLinkExportacao(url);
    } catch (e) {
      // ignore: avoid_print
      print('Erro ao exportar despesas em PDF: $e');
      setState(() => _exportando = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Erro ao gerar exportação: ${e.toString().replaceFirst('Exception: ', '')}'),
            backgroundColor: Colors.red));
      }
    }
  }

  void _mostrarUpsellPremium() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Recurso Premium'),
        content: const Text(
            'A exportação em PDF é exclusiva do plano Premium. Ative o '
            'Premium em Perfil para usar esse e outros recursos.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Entendi')),
        ],
      ),
    );
  }

  void _mostrarLinkExportacao(String url) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Exportação pronta'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'Copie o link abaixo e abra no navegador para baixar a planilha das despesas filtradas -- pronta para prestação de contas.'),
            const SizedBox(height: 12),
            SelectableText(url,
                style: const TextStyle(fontSize: 12, color: kPrimaryColor)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Fechar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kPrimaryColor),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: url));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Link copiado!'),
                  backgroundColor: Colors.green));
            },
            child: const Text('Copiar link',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _verComprovante(String url) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: InteractiveViewer(
          child: Image.network(url,
              errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Não foi possível carregar o comprovante'),
                  )),
        ),
      ),
    );
  }

  Future<void> _abrirFormulario({Despesa? despesa}) async {
    final descricaoCtrl = TextEditingController(text: despesa?.descricao ?? '');
    final valorCtrl = TextEditingController(
        text: despesa != null ? doubleParaMoedaMascarada(despesa.valor) : '');
    Categoria? categoriaSelecionada = despesa != null
        ? _categorias.firstWhere((c) => c.idCategoria == despesa.idCategoria,
            orElse: () => _categorias.first)
        : (_categorias.isNotEmpty ? _categorias.first : null);
    String formaPagamento = despesa?.formaPagamento ?? 'Cartão de crédito';

    // A despesa precisa estar dentro do período da viagem -- igual a
    // despesas_screen.dart, limitando o próprio seletor de data.
    final DateTime limiteInicioViagem =
        DateTime.tryParse(_viagem.dataInicio) ?? DateTime(2020);
    DateTime limiteFimViagem =
        DateTime.tryParse(_viagem.dataFim) ?? DateTime(2030);
    if (limiteFimViagem.isBefore(limiteInicioViagem)) {
      limiteFimViagem = limiteInicioViagem;
    }

    DateTime dataSelecionada = despesa?.data != null
        ? DateTime.tryParse(despesa!.data) ?? DateTime.now()
        : DateTime.now();
    if (dataSelecionada.isBefore(limiteInicioViagem)) {
      dataSelecionada = limiteInicioViagem;
    } else if (dataSelecionada.isAfter(limiteFimViagem)) {
      dataSelecionada = limiteFimViagem;
    }

    String? comprovanteUrlExistente = despesa?.fotoUrl;
    Uint8List? comprovanteBytes;
    bool comprovanteAlterado = false;

    final formas = [
      'Cartão de crédito',
      'Cartão de débito',
      'Dinheiro',
      'Pix',
      'Outros'
    ];

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateModal) {
          return Padding(
          padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
              left: 20,
              right: 20,
              top: 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  despesa != null ? 'Editar despesa' : 'Nova despesa',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                const Text('Categoria',
                    style: TextStyle(fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _categorias.map((c) {
                      final selecionada =
                          categoriaSelecionada?.idCategoria == c.idCategoria;
                      return GestureDetector(
                        onTap: () =>
                            setStateModal(() => categoriaSelecionada = c),
                        child: Container(
                          margin: const EdgeInsets.only(right: 10),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: selecionada ? kPrimaryColor : kBackground,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            children: [
                              Icon(_iconeCategoria(c.icone),
                                  color: selecionada ? Colors.white : kTextGrey,
                                  size: 22),
                              Text(c.nome,
                                  style: TextStyle(
                                      fontSize: 10,
                                      color: selecionada
                                          ? Colors.white
                                          : kTextGrey)),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: descricaoCtrl,
                  decoration: InputDecoration(
                    labelText: 'Descrição',
                    hintText: 'Ex.: Almoço em restaurante',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: valorCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [MoedaInputFormatter()],
                        decoration: InputDecoration(
                          labelText: 'Valor ($_moedaAtual)',
                          prefixText: '${simboloMoeda(_moedaAtual)} ',
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: () async {
                          final data = await showDatePicker(
                            context: ctx,
                            initialDate: dataSelecionada,
                            firstDate: limiteInicioViagem,
                            lastDate: limiteFimViagem,
                            builder: (ctx, child) => Theme(
                              data: Theme.of(ctx).copyWith(
                                colorScheme: const ColorScheme.light(
                                    primary: kPrimaryColor),
                              ),
                              child: child!,
                            ),
                          );
                          if (data != null) {
                            setStateModal(() => dataSelecionada = data);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey[400]!),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.calendar_today,
                                  size: 16, color: kTextGrey),
                              const SizedBox(width: 6),
                              Text(
                                '${dataSelecionada.day.toString().padLeft(2, '0')}/${dataSelecionada.month.toString().padLeft(2, '0')}/${dataSelecionada.year}',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: formaPagamento,
                  decoration: InputDecoration(
                    labelText: 'Forma de pagamento',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  items: formas
                      .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                      .toList(),
                  onChanged: (v) =>
                      setStateModal(() => formaPagamento = v ?? formas.first),
                ),
                const SizedBox(height: 14),
                const Text('Comprovante (opcional)',
                    style: TextStyle(fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (comprovanteBytes != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(comprovanteBytes!,
                            width: 56, height: 56, fit: BoxFit.cover),
                      )
                    else if (!comprovanteAlterado &&
                        comprovanteUrlExistente != null &&
                        comprovanteUrlExistente!.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(comprovanteUrlExistente!,
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                                width: 56,
                                height: 56,
                                color: kBackground,
                                child: const Icon(Icons.receipt_long,
                                    color: kTextGrey))),
                      )
                    else
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: kBackground,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.receipt_long,
                            color: kTextGrey),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            onPressed: () async {
                              final fonte = await showModalBottomSheet<
                                  ImageSource>(
                                context: context,
                                builder: (ctx) => SafeArea(
                                  child: Wrap(
                                    children: [
                                      ListTile(
                                        leading: const Icon(
                                            Icons.photo_camera_outlined),
                                        title: const Text('Tirar foto'),
                                        onTap: () => Navigator.pop(
                                            ctx, ImageSource.camera),
                                      ),
                                      ListTile(
                                        leading: const Icon(
                                            Icons.photo_library_outlined),
                                        title:
                                            const Text('Escolher da galeria'),
                                        onTap: () => Navigator.pop(
                                            ctx, ImageSource.gallery),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                              if (fonte == null) return;
                              final picker = ImagePicker();
                              final arquivo = await picker.pickImage(
                                source: fonte,
                                maxWidth: 1000,
                                maxHeight: 1000,
                                imageQuality: 70,
                              );
                              if (arquivo != null) {
                                final bytes = await arquivo.readAsBytes();
                                setStateModal(() {
                                  comprovanteBytes = bytes;
                                  comprovanteAlterado = true;
                                });
                              }
                            },
                            icon: const Icon(Icons.attach_file, size: 16),
                            label: Text(
                                comprovanteBytes != null ||
                                        (!comprovanteAlterado &&
                                            comprovanteUrlExistente != null &&
                                            comprovanteUrlExistente!
                                                .isNotEmpty)
                                    ? 'Trocar'
                                    : 'Anexar'),
                          ),
                          if (comprovanteBytes != null ||
                              (!comprovanteAlterado &&
                                  comprovanteUrlExistente != null &&
                                  comprovanteUrlExistente!.isNotEmpty))
                            TextButton.icon(
                              onPressed: () => setStateModal(() {
                                comprovanteBytes = null;
                                comprovanteUrlExistente = null;
                                comprovanteAlterado = true;
                              }),
                              icon: const Icon(Icons.delete,
                                  size: 16, color: Colors.red),
                              label: const Text('Remover',
                                  style: TextStyle(color: Colors.red)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: () async {
                      if (descricaoCtrl.text.trim().isEmpty ||
                          valorCtrl.text.trim().isEmpty ||
                          categoriaSelecionada == null) {
                        return;
                      }
                      Navigator.pop(ctx);
                      final dataStr =
                          '${dataSelecionada.year}-${dataSelecionada.month.toString().padLeft(2, '0')}-${dataSelecionada.day.toString().padLeft(2, '0')}';

                      try {
                        String? fotoUrl = comprovanteUrlExistente;
                        if (comprovanteAlterado) {
                          if (comprovanteBytes != null) {
                            final caminho =
                                '$_idUsuario/despesas/${DateTime.now().millisecondsSinceEpoch}.jpg';
                            fotoUrl = await StorageService()
                                .upload(caminho, comprovanteBytes!);
                          } else {
                            fotoUrl = null;
                          }
                        }

                        if (despesa != null) {
                          await DespesaService().atualizar({
                            'id_despesa': despesa.idDespesa,
                            'descricao': descricaoCtrl.text.trim(),
                            'valor': moedaParaDouble(valorCtrl.text),
                            'data': dataStr,
                            'forma_pagamento': formaPagamento,
                            'categoria_id': categoriaSelecionada!.idCategoria,
                            'foto_url': fotoUrl,
                          });
                        } else {
                          await DespesaService().cadastrar({
                            'descricao': descricaoCtrl.text.trim(),
                            'valor': moedaParaDouble(valorCtrl.text),
                            'data': dataStr,
                            'forma_pagamento': formaPagamento,
                            'viagem_id': _viagem.idViagem,
                            'categoria_id': categoriaSelecionada!.idCategoria,
                            'foto_url': fotoUrl,
                          });
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(
                                  'Não foi possível salvar a despesa agora: ${e.toString().replaceFirst('Exception: ', '')}'),
                              backgroundColor: Colors.red));
                        }
                      } finally {
                        await _carregarDespesas();
                        await _recarregarViagem();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimaryColor,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(despesa != null ? 'Salvar' : 'Salvar despesa',
                        style: const TextStyle(fontSize: 16)),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        );
        },
      ),
    );
  }

  Future<void> _confirmarRemocaoDespesa(Despesa despesa) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover Despesa'),
        content: Text('Deseja remover "${despesa.descricao}"?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remover', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmado != true) return;
    try {
      await DespesaService().remover(despesa.idDespesa!);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Não foi possível remover a despesa agora: ${e.toString().replaceFirst('Exception: ', '')}'),
            backgroundColor: Colors.red));
      }
    } finally {
      await _carregarDespesas();
      await _recarregarViagem();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtros = ['Todas', ..._categorias.map((c) => c.nome)];
    final ativa = _viagemAtivaId == _viagem.idViagem;

    // Esta tela é aberta por cima do MainScreen (Navigator.push), então
    // fica FORA do ResponsiveBody que o MainScreen aplica nas abas. Envolve
    // a tela INTEIRA (inclusive a AppBar) -- só o body não basta: a barra
    // de cima continuava esticada até a largura da janela e a tela
    // parecia "expandir" ao abrir uma viagem.
    return ResponsiveBody(
      child: Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        title: Text(_viagem.nome,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: kTextDark,
        elevation: 0,
        actions: [
          if (!_loading) ...[
            _exportando
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: kPrimaryColor)),
                  )
                : PopupMenuButton<String>(
                    icon: const Icon(Icons.ios_share),
                    tooltip: 'Exportar despesas',
                    onSelected: (opcao) {
                      if (opcao == 'csv') _exportar();
                      if (opcao == 'xlsx') _exportarXlsx();
                      if (opcao == 'pdf') _exportarPdf();
                    },
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(
                        value: 'csv',
                        child: Text('Exportar em CSV'),
                      ),
                      const PopupMenuItem(
                        value: 'xlsx',
                        child: Text('Exportar em Excel (.xlsx)'),
                      ),
                      PopupMenuItem(
                        value: 'pdf',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Exportar em PDF'),
                            if (!_premium) ...[
                              const SizedBox(width: 6),
                              const Icon(Icons.lock,
                                  size: 14, color: kTextGrey),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'Nova despesa',
              onPressed: () => _abrirFormulario(),
            ),
          ],
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: kPrimaryColor))
          : Column(
              children: [
                // Tudo (foto, dados da viagem, filtros e despesas) rola
                // junto numa lista só -- antes só a lista de despesas
                // rolava e o cabeçalho ficava parado, ocupando boa parte
                // da tela. Só a barra de Total continua fixa embaixo.
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 6),
                    children: [
                Stack(
                  children: [
                    _buildFotoViagem(),
                    if (ativa)
                      Positioned(
                        top: 10,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: kAccentGold,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text('Ativa no dashboard',
                              style: TextStyle(
                                  color: kPrimaryColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                    if (!_souDono)
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: kPrimaryLight,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text('Compartilhada com você',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                  ],
                ),
                Container(
                  width: double.infinity,
                  color: Colors.white,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: Icon(ativa ? Icons.star : Icons.star_border,
                                color: kAccentGold, size: 24),
                            tooltip: ativa
                                ? 'Remover como viagem ativa'
                                : 'Definir como viagem ativa',
                            onPressed: _definirComoAtiva,
                          ),
                          if (_souDono) ...[
                            IconButton(
                              icon: const Icon(Icons.person_add_alt,
                                  color: kPrimaryLight, size: 22),
                              tooltip: 'Convidar para a viagem',
                              onPressed: _convidar,
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit,
                                  color: kPrimaryColor, size: 22),
                              tooltip: 'Editar viagem',
                              onPressed: _editar,
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete,
                                  color: Colors.red, size: 22),
                              tooltip: 'Remover viagem',
                              onPressed: _confirmarRemocaoViagem,
                            ),
                          ],
                        ],
                      ),
                      Text(_viagem.destino,
                          style: const TextStyle(
                              color: kTextGrey, fontSize: 15)),
                      Text('${_viagem.dataInicio} · ${_viagem.dataFim}',
                          style: const TextStyle(
                              color: kTextGrey, fontSize: 12)),
                      const SizedBox(height: 8),
                      Text(
                        'Gasto total: ${formatarMoeda(_viagem.totalGasto, _viagem.moedaLocal)}',
                        style:
                            const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(
                        value:
                            (_viagem.percentualGasto / 100).clamp(0.0, 1.0),
                        backgroundColor: Colors.grey[200],
                        color: _viagem.percentualGasto > 100
                            ? kAlertRust
                            : kPrimaryColor,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      Text('${_viagem.percentualGasto}% do orçamento',
                          style: const TextStyle(
                              color: kTextGrey, fontSize: 12)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Container(
                  width: double.infinity,
                  color: Colors.white,
                  padding:
                      const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Despesas desta viagem',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                ),
                Container(
                  color: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: filtros.map((f) {
                        final selecionado = _filtroCategoria == f;
                        return GestureDetector(
                          onTap: () => setState(() => _filtroCategoria = f),
                          child: Container(
                            margin: const EdgeInsets.only(right: 8),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: selecionado ? kPrimaryColor : kBackground,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(f,
                                style: TextStyle(
                                    color:
                                        selecionado ? Colors.white : kTextGrey,
                                    fontSize: 13)),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                if (_despesasFiltradas.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                        child: Text('Nenhuma despesa registrada',
                            style: TextStyle(color: kTextGrey))),
                  )
                else
                  ...List.generate(_despesasFiltradas.length, (i) {
                            final d = _despesasFiltradas[i];
                            return Container(
                              margin: EdgeInsets.fromLTRB(
                                  16, i == 0 ? 16 : 0, 16, 10),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor:
                                        kPrimaryColor.withValues(alpha: 0.1),
                                    child: Icon(_iconeCategoria(d.icone),
                                        color: kPrimaryColor, size: 20),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(d.descricao,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w500)),
                                            ),
                                            if (d.fotoUrl != null &&
                                                d.fotoUrl!.isNotEmpty)
                                              GestureDetector(
                                                onTap: () =>
                                                    _verComprovante(d.fotoUrl!),
                                                child: const Padding(
                                                  padding: EdgeInsets.only(
                                                      left: 6),
                                                  child: Icon(
                                                      Icons.attach_file,
                                                      size: 14,
                                                      color: kPrimaryColor),
                                                ),
                                              ),
                                          ],
                                        ),
                                        Text(
                                          '${d.categoria} · ${d.hora ?? d.data}',
                                          style: const TextStyle(
                                              color: kTextGrey, fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        formatarMoeda(d.valor, _moedaAtual),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold),
                                      ),
                                      Row(
                                        children: [
                                          IconButton(
                                            icon: const Icon(Icons.edit,
                                                size: 16, color: kPrimaryColor),
                                            onPressed: () =>
                                                _abrirFormulario(despesa: d),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(),
                                          ),
                                          const SizedBox(width: 8),
                                          IconButton(
                                            icon: const Icon(Icons.delete,
                                                size: 16, color: Colors.red),
                                            onPressed: () =>
                                                _confirmarRemocaoDespesa(d),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                  }),
                    ],
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  color: kPrimaryColor,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16)),
                      Text(
                        formatarMoeda(_totalFiltrado, _moedaAtual),
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 18),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    ),
    );
  }
}
