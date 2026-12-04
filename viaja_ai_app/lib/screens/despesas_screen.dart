import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import '../constants.dart';
import '../models/despesa.dart';
import '../models/viagem.dart';
import '../services/viagem_service.dart';
import '../services/storage_service.dart';
import '../utils/moedas.dart';
import '../utils/moeda_formatter.dart';
import '../utils/exportacao.dart';

class DespesasScreen extends StatefulWidget {
  const DespesasScreen({super.key});

  @override
  State<DespesasScreen> createState() => _DespesasScreenState();
}

class _DespesasScreenState extends State<DespesasScreen> {
  List<Viagem> _viagens = [];
  List<Despesa> _despesas = [];
  List<Categoria> _categorias = [];
  Viagem? _viagemSelecionada;
  String _filtroCategoria = 'Todas';
  bool _loading = true;
  bool _exportando = false;
  bool _premium = false;
  late final String _idUsuario;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _loading = true);
    _idUsuario = Supabase.instance.client.auth.currentUser!.id;
    try {
      final viagens = await ViagemService().listar(_idUsuario);
      final categorias = await DespesaService().listarCategorias();
      setState(() {
        _viagens = viagens;
        _categorias = categorias;
        if (_viagemSelecionada == null && viagens.isNotEmpty) {
          _viagemSelecionada = viagens.first;
        }
        _loading = false;
      });
      if (_viagemSelecionada != null) {
        await _carregarDespesas();
      }
      _carregarPremium();
    } catch (_) {
      setState(() => _loading = false);
    }
  }

  // Exportação em PDF (v8) é recurso Premium — carrega o status à parte
  // pra não atrasar o carregamento normal da tela caso essa consulta
  // demore ou falhe.
  Future<void> _carregarPremium() async {
    try {
      final perfil = await Supabase.instance.client
          .from('profiles')
          .select('premium')
          .eq('id', _idUsuario)
          .maybeSingle();
      if (mounted) {
        setState(() => _premium = (perfil?['premium'] as bool?) ?? false);
      }
    } catch (_) {}
  }

  Future<void> _carregarDespesas() async {
    if (_viagemSelecionada == null) return;
    try {
      final despesas =
          await DespesaService().listar(_viagemSelecionada!.idViagem!);
      setState(() => _despesas = despesas);
    } catch (_) {}
  }

  List<Despesa> get _despesasFiltradas {
    if (_filtroCategoria == 'Todas') return _despesas;
    return _despesas.where((d) => d.categoria == _filtroCategoria).toList();
  }

  double get _totalFiltrado =>
      _despesasFiltradas.fold(0, (soma, d) => soma + d.valor);

  String get _moedaAtual => _viagemSelecionada?.moedaLocal ?? 'BRL';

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
      // BOM (marca de ordem de bytes) + UTF-8 de verdade: sem isso, o Excel
      // no Windows abre o CSV lendo os acentos errado (ou pior — antes daqui
      // usava "codeUnits" em vez de UTF-8, que não é a mesma coisa e corrompe
      // qualquer caractere fora do intervalo Latin-1, tipo emoji numa
      // descrição de despesa).
      final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);
      // DEF-03: sanitiza acentuação e qualquer outro caractere que o
      // Supabase Storage não aceite na chave do arquivo (ver
      // sanitizarNomeArquivo em lib/utils/exportacao.dart).
      final nomeViagem = sanitizarNomeArquivo(_viagemSelecionada?.nome ?? 'viagem');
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
      final nomeViagem = sanitizarNomeArquivo(_viagemSelecionada?.nome ?? 'viagem');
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
        nomeViagem: _viagemSelecionada?.nome ?? '',
      );
      final nomeViagem = sanitizarNomeArquivo(_viagemSelecionada?.nome ?? 'viagem');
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
                'Copie o link abaixo e abra no navegador para baixar a planilha (CSV) das despesas filtradas — pronta para prestação de contas.'),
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

    // A despesa precisa estar dentro do período da viagem selecionada —
    // isso é imposto limitando o próprio seletor de data abaixo a esse
    // intervalo (firstDate/lastDate), em vez de só validar depois.
    final viagemAtual = _viagemSelecionada!;
    final DateTime limiteInicioViagem =
        DateTime.tryParse(viagemAtual.dataInicio) ?? DateTime(2020);
    DateTime limiteFimViagem =
        DateTime.tryParse(viagemAtual.dataFim) ?? DateTime(2030);
    // Protege o showDatePicker (que exige firstDate <= lastDate) contra
    // uma viagem com dado inconsistente (data_fim antes de data_inicio).
    if (limiteFimViagem.isBefore(limiteInicioViagem)) {
      limiteFimViagem = limiteInicioViagem;
    }

    DateTime dataSelecionada = despesa?.data != null
        ? DateTime.tryParse(despesa!.data) ?? DateTime.now()
        : DateTime.now();
    // Garante que a data inicial do formulário já caia dentro do período
    // da viagem (ex.: ao criar uma despesa nova numa viagem que já
    // terminou ou que ainda não começou, "hoje" ficaria fora do range).
    if (dataSelecionada.isBefore(limiteInicioViagem)) {
      dataSelecionada = limiteInicioViagem;
    } else if (dataSelecionada.isAfter(limiteFimViagem)) {
      dataSelecionada = limiteFimViagem;
    }

    // RF22 — comprovante anexado à despesa (simples foto opcional, sem
    // leitura automática por IA — o usuário só guarda a imagem da nota).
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

                // Seletor de categoria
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
                        // Máscara monetária (v9): mesmo padrão usado no
                        // orçamento da viagem (nova_viagem_screen.dart) --
                        // evita o valor "sumir" como R\$ 0,00 quando
                        // alguém digita com vírgula decimal.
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

                // Comprovante (RF22) — anexo simples e opcional, sem IA:
                // serve só para o usuário guardar a foto da nota fiscal.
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
                              // Deixa escolher entre tirar a foto na hora
                              // (pede permissão de câmera do aparelho) ou
                              // anexar uma imagem já existente da galeria.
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

                      // DEF-04: o mesmo problema do botão de remover (ver
                      // _confirmarRemocao) existia aqui — qualquer exceção
                      // no upload do comprovante ou no cadastrar/atualizar
                      // ficava sem tratamento, virava só um erro no console
                      // e _carregarDespesas() nunca era chamado, deixando a
                      // tela desatualizada até um reload manual.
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
                            'viagem_id': _viagemSelecionada!.idViagem,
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

  // DEF-04: antes, se DespesaService().remover() lançasse qualquer
  // exceção (ex.: uma falha de rede, ou uma resposta do Supabase que o
  // cliente não conseguisse interpretar), ela não era tratada aqui nem
  // em nenhum lugar acima na pilha de chamadas — o Flutter só imprimia
  // a exceção não tratada no console (o "erro JavaScript recorrente"
  // relatado nos testes) e _carregarDespesas() nunca chegava a rodar,
  // deixando a despesa removida ainda visível na tela até o usuário
  // recarregar a página manualmente. Mesmo quando remover() tinha
  // sucesso, qualquer problema OUTRO após ele (ex.: no próprio
  // _carregarDespesas) ficava igualmente sem tratamento. Agora o fluxo
  // inteiro fica em try/catch, com uma mensagem de erro visível ao
  // usuário em vez de um erro silencioso só no console, e
  // _carregarDespesas() roda sempre no finally — inclusive quando algo
  // falha — para a lista nunca ficar dessincronizada do servidor sem
  // precisar de um reload manual da página.
  Future<void> _confirmarRemocao(Despesa despesa) async {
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtros = ['Todas', ..._categorias.map((c) => c.nome)];

    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        title: const Text('Minhas despesas',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: kTextDark,
        elevation: 0,
        actions: [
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
                            const Icon(Icons.lock, size: 14, color: kTextGrey),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
          // "+" minimalista no canto superior direito — antes era um
          // FloatingActionButton flutuante, que sobrepunha a barra de
          // Total na parte inferior da tela.
          if (_viagemSelecionada != null)
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'Nova despesa',
              onPressed: () => _abrirFormulario(),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kPrimaryColor))
          : Column(
              children: [
                // Seletor de viagem
                if (_viagens.isNotEmpty)
                  Container(
                    color: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: DropdownButtonFormField<Viagem>(
                      initialValue: _viagemSelecionada,
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      ),
                      items: _viagens
                          .map((v) =>
                              DropdownMenuItem(value: v, child: Text(v.nome)))
                          .toList(),
                      onChanged: (v) {
                        setState(() => _viagemSelecionada = v);
                        _carregarDespesas();
                      },
                    ),
                  ),

                // Filtros de categoria
                Container(
                  color: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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

                // Lista de despesas
                Expanded(
                  child: _despesasFiltradas.isEmpty
                      ? const Center(
                          child: Text('Nenhuma despesa registrada',
                              style: TextStyle(color: kTextGrey)))
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: _despesasFiltradas.length,
                          itemBuilder: (ctx, i) {
                            final d = _despesasFiltradas[i];
                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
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
                                                _confirmarRemocao(d),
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
                          },
                        ),
                ),

                // Total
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
    );
  }
}
