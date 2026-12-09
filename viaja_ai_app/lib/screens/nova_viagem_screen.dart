import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import '../constants.dart';
import '../models/viagem.dart';
import '../services/viagem_service.dart';
import '../services/storage_service.dart';
import '../utils/moedas.dart';
import '../utils/moeda_formatter.dart';
import '../widgets/responsive_body.dart';

class NovaViagemScreen extends StatefulWidget {
  final Viagem? viagem;
  const NovaViagemScreen({super.key, this.viagem});

  @override
  State<NovaViagemScreen> createState() => _NovaViagemScreenState();
}

class _NovaViagemScreenState extends State<NovaViagemScreen> {
  final _nomeCtrl = TextEditingController();
  final _destinoCtrl = TextEditingController();
  final _orcamentoCtrl = TextEditingController();
  DateTime? _dataInicio;
  DateTime? _dataFim;
  bool _loading = false;
  String _moedaLocal = 'BRL';

  // Foto: _fotoUrlExistente é a que já está salva (modo edição);
  // _imagemBytes é uma foto NOVA escolhida nesta sessão, ainda não enviada.
  // _fotoAlterada controla se, ao salvar, precisamos subir/limpar a foto.
  String? _fotoUrlExistente;
  Uint8List? _imagemBytes;
  bool _fotoAlterada = false;

  bool get _editando => widget.viagem != null;

  @override
  void initState() {
    super.initState();
    if (_editando) {
      _nomeCtrl.text = widget.viagem!.nome;
      _destinoCtrl.text = widget.viagem!.destino;
      _orcamentoCtrl.text = doubleParaMoedaMascarada(widget.viagem!.orcamento);
      _dataInicio = DateTime.tryParse(widget.viagem!.dataInicio);
      _dataFim = DateTime.tryParse(widget.viagem!.dataFim);
      _fotoUrlExistente = widget.viagem!.fotoUrl;
      _moedaLocal = widget.viagem!.moedaLocal;
    }
  }

  void _mostrarErro(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: Colors.red));
  }

  Future<void> _selecionarImagem() async {
    try {
      final picker = ImagePicker();
      // Usa gallery — funciona em web, Android e iOS
      final pickedFile = await picker.pickImage(
        source: ImageSource.gallery,
        // Resolucao maior que antes (era 800x800/70%): com a tela de
        // viagens exibindo essa foto numa largura de ate 480px logicos,
        // uma tela com devicePixelRatio alto (notebook/monitor comuns
        // tem 1.5-2x) ja pede mais de 800px reais pra nao ampliar a
        // imagem alem da resolucao original (o que borra o resultado).
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (pickedFile != null) {
        final bytes = await pickedFile.readAsBytes();
        setState(() {
          _imagemBytes = bytes;
          _fotoAlterada = true;
        });
      }
    } catch (e) {
      _mostrarErro('Erro ao selecionar imagem');
    }
  }

  Future<void> _selecionarData(bool isInicio) async {
    // RF: ao escolher a data de FIM, a data de início já selecionada (se
    // houver) vira o limite mínimo selecionável no calendário, pra nunca
    // deixar o usuário escolher um fim anterior ao início.
    final limiteMinimo =
        (!isInicio && _dataInicio != null) ? _dataInicio! : DateTime(2020);

    DateTime dataInicial;
    if (isInicio) {
      dataInicial = _dataInicio ?? DateTime.now();
    } else if (_dataFim != null && !_dataFim!.isBefore(limiteMinimo)) {
      dataInicial = _dataFim!;
    } else {
      dataInicial = limiteMinimo;
    }

    final data = await showDatePicker(
      context: context,
      initialDate: dataInicial,
      firstDate: limiteMinimo,
      lastDate: DateTime(2030),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(primary: kPrimaryColor),
        ),
        child: child!,
      ),
    );
    if (data != null) {
      // Uma viagem com data no passado é uma situação válida (ex.: o
      // usuário está cadastrando uma viagem que já aconteceu, só para
      // controle dos gastos), mas é incomum o suficiente pra merecer um
      // aviso — sem bloquear o usuário de continuar.
      final hoje = DateTime.now();
      final hojeSemHora = DateTime(hoje.year, hoje.month, hoje.day);
      if (data.isBefore(hojeSemHora) && mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Data no passado'),
            content: Text(
              'A data selecionada (${_formatarData(data)}) já passou. '
              'Você pode continuar normalmente se for esse o caso.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Entendi'),
              ),
            ],
          ),
        );
      }
      setState(() {
        if (isInicio) {
          _dataInicio = data;
          // Se já havia uma data de fim escolhida e ela ficou anterior à
          // nova data de início, empurra o fim junto -- a viagem nunca
          // pode terminar antes de começar.
          if (_dataFim != null && _dataFim!.isBefore(data)) {
            _dataFim = data;
          }
        } else {
          _dataFim = data;
        }
      });
    }
  }

  String _formatarData(DateTime? data) {
    if (data == null) return 'Selecionar data';
    return '${data.day.toString().padLeft(2, '0')}/${data.month.toString().padLeft(2, '0')}/${data.year}';
  }

  String _toIso(DateTime data) =>
      '${data.year}-${data.month.toString().padLeft(2, '0')}-${data.day.toString().padLeft(2, '0')}';

  Future<void> _salvar() async {
    if (_nomeCtrl.text.trim().isEmpty ||
        _destinoCtrl.text.trim().isEmpty ||
        _dataInicio == null ||
        _dataFim == null) {
      _mostrarErro('Preencha todos os campos obrigatórios');
      return;
    }
    final orcamentoInformado = moedaParaDouble(_orcamentoCtrl.text);
    if (orcamentoInformado < 0) {
      _mostrarErro('O orçamento não pode ser negativo');
      return;
    }
    setState(() => _loading = true);
    final idUsuario = Supabase.instance.client.auth.currentUser!.id;

    try {
      // Só mexe no Storage se o usuário trocou ou removeu a foto nesta tela.
      String? fotoUrl = _fotoUrlExistente;
      if (_fotoAlterada) {
        if (_imagemBytes != null) {
          final caminho =
              '$idUsuario/viagens/${DateTime.now().millisecondsSinceEpoch}.jpg';
          fotoUrl = await StorageService().upload(caminho, _imagemBytes!);
        } else {
          fotoUrl = null;
        }
      }

      final resultado = _editando
          ? await ViagemService().atualizar({
              'id_viagem': widget.viagem!.idViagem,
              'nome': _nomeCtrl.text.trim(),
              'destino': _destinoCtrl.text.trim(),
              'foto_url': fotoUrl,
              'data_inicio': _toIso(_dataInicio!),
              'data_fim': _toIso(_dataFim!),
              'orcamento': orcamentoInformado,
              'moeda_local': _moedaLocal,
            })
          : await ViagemService().cadastrar({
              'nome': _nomeCtrl.text.trim(),
              'destino': _destinoCtrl.text.trim(),
              'foto_url': fotoUrl,
              'data_inicio': _toIso(_dataInicio!),
              'data_fim': _toIso(_dataFim!),
              'orcamento': orcamentoInformado,
              'user_id': idUsuario,
              'moeda_local': _moedaLocal,
            });

      // DEF (v9): antes esta tela não conferia o retorno de
      // cadastrar()/atualizar() -- mesmo quando o salvamento falhava
      // (ex.: RLS, coluna obrigatória faltando), esses métodos já
      // tratavam a exceção e devolviam {'code': 500, ...} em vez de
      // lançar, e a tela fechava do mesmo jeito como se tivesse dado
      // certo. A viagem não aparecia na lista depois, sem nenhum aviso
      // do motivo.
      if (resultado['code'] != 200) {
        _mostrarErro(
            (resultado['mensagem'] as String?) ?? 'Erro ao salvar viagem');
        setState(() => _loading = false);
        return;
      }
      // Devolve a data de início salva pra quem chamou esta tela (a lista
      // de viagens) poder ajustar o filtro por ano e garantir que a
      // viagem recém-criada/editada fique visível na hora, mesmo que o
      // filtro estivesse em outro ano -- ver viagens_screen.dart.
      if (mounted) Navigator.pop(context, _toIso(_dataInicio!));
    } catch (e) {
      _mostrarErro(
          'Erro ao salvar viagem: ${e.toString().replaceFirst('Exception: ', '')}');
    }
    setState(() => _loading = false);
  }

  Widget _buildFoto() {
    if (_imagemBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.memory(
          _imagemBytes!,
          width: 140,
          height: 140,
          fit: BoxFit.cover,
        ),
      );
    }
    if (!_fotoAlterada &&
        _fotoUrlExistente != null &&
        _fotoUrlExistente!.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.network(
          _fotoUrlExistente!,
          width: 140,
          height: 140,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fotoVazia(),
        ),
      );
    }
    return _fotoVazia();
  }

  Widget _fotoVazia() {
    return Container(
      width: 140,
      height: 140,
      decoration: BoxDecoration(
        color: kBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.camera_alt_outlined, color: kTextGrey, size: 32),
          SizedBox(height: 4),
          Text(
            'Adicionar foto\ndo destino',
            textAlign: TextAlign.center,
            style: TextStyle(color: kTextGrey, fontSize: 11),
          ),
        ],
      ),
    );
  }

  bool get _temFotoParaMostrar =>
      _imagemBytes != null ||
      (!_fotoAlterada && _fotoUrlExistente != null && _fotoUrlExistente!.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: kTextDark,
        title: Text(_editando ? 'Editar viagem' : 'Nova viagem',
            style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ResponsiveBody(
        child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Nova viagem',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const Text('Informe os dados da sua viagem',
                style: TextStyle(color: kTextGrey)),
            const SizedBox(height: 24),

            // Seletor de foto
            Center(
              child: GestureDetector(
                onTap: _selecionarImagem,
                child: Stack(
                  children: [
                    _buildFoto(),
                    if (_temFotoParaMostrar)
                      Positioned(
                        bottom: 6,
                        right: 6,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: kPrimaryColor,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.edit,
                              color: Colors.white, size: 14),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_temFotoParaMostrar)
              Center(
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    _imagemBytes = null;
                    _fotoUrlExistente = null;
                    _fotoAlterada = true;
                  }),
                  icon: const Icon(Icons.delete, color: Colors.red, size: 16),
                  label: const Text('Remover foto',
                      style: TextStyle(color: Colors.red, fontSize: 13)),
                ),
              ),
            const SizedBox(height: 20),

            TextField(
              controller: _nomeCtrl,
              decoration: InputDecoration(
                labelText: 'Nome da viagem',
                hintText: 'Ex.: Férias em Paris',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _destinoCtrl,
              decoration: InputDecoration(
                labelText: 'Destino',
                hintText: 'Ex.: Paris, França',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 14),

            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => _selecionarData(true),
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
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Data de início',
                                  style: TextStyle(
                                      color: kTextGrey, fontSize: 11)),
                              Text(_formatarData(_dataInicio),
                                  style: const TextStyle(fontSize: 13)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _selecionarData(false),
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
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Data de fim',
                                  style: TextStyle(
                                      color: kTextGrey, fontSize: 11)),
                              Text(_formatarData(_dataFim),
                                  style: const TextStyle(fontSize: 13)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _orcamentoCtrl,
                    keyboardType: TextInputType.number,
                    // Máscara monetária (v9): já formata com separador de
                    // milhar e vírgula decimal enquanto digita, então não
                    // tem mais como digitar um valor negativo ou num
                    // formato que double.tryParse não entendesse.
                    inputFormatters: [MoedaInputFormatter()],
                    decoration: InputDecoration(
                      labelText: 'Orçamento previsto (opcional)',
                      prefixText: '${simboloMoeda(_moedaLocal)} ',
                      hintText: '0,00',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: _moedaLocal,
                    decoration: InputDecoration(
                      labelText: 'Moeda local',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    items: kMoedas.keys
                        .map((codigo) => DropdownMenuItem(
                            value: codigo, child: Text(codigo)))
                        .toList(),
                    onChanged: (v) =>
                        setState(() => _moedaLocal = v ?? _moedaLocal),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Moeda usada no destino — é nela que o orçamento e as '
                'despesas desta viagem serão exibidos (ex.: EUR para uma '
                'viagem à Europa).',
                style: TextStyle(fontSize: 11.5, color: kTextGrey.withValues(alpha: 0.9)),
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _loading ? null : _salvar,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimaryColor,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: _loading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('Salvar viagem',
                        style: TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
