import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants.dart';
import '../models/viagem.dart';
import '../services/auth_service.dart';
import '../services/viagem_service.dart';
import '../services/layout_preference_service.dart';
import '../utils/moedas.dart';
import 'nova_viagem_screen.dart';
import 'viagem_detalhe_screen.dart';

class ViagensScreen extends StatefulWidget {
  const ViagensScreen({super.key});

  @override
  State<ViagensScreen> createState() => _ViagensScreenState();
}

class _ViagensScreenState extends State<ViagensScreen> {
  List<Viagem> _viagens = [];
  bool _loading = true;
  bool _premium = false;
  // v9: era "late final" -- quebrava com LateInitializationError na
  // segunda vez que _carregar() rodava (ex.: depois de cadastrar ou
  // editar uma viagem), porque esse campo só podia ser atribuído uma
  // vez. Esse erro acontecia ANTES do try/catch de _carregar(), então
  // não era capturado -- a tela ficava carregando pra sempre, dando a
  // impressão de que a viagem não tinha sido salva.
  late String _idUsuario;
  String? _viagemAtivaId;

  // Filtro por ano (v9): evita uma lista gigante com viagens de todos os
  // anos misturadas. null = "Todos os anos". Só define o padrão (ano
  // atual) no primeiro carregamento — um refresh/edição não deve
  // resetar o filtro que a pessoa escolheu.
  int? _anoFiltro;

  // v9: guarda o motivo quando _carregar() falha (ex.: erro 500 do
  // banco), pra tela conseguir distinguir "erro ao carregar" de
  // "nenhuma viagem cadastrada" -- antes os dois casos pareciam
  // idênticos (lista vazia), escondendo problemas reais do banco atrás
  // da mesma mensagem de "nenhuma viagem".
  String? _erroCarregar;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _loading = true);
    _idUsuario = Supabase.instance.client.auth.currentUser!.id;
    try {
      final lista = await ViagemService().listar(_idUsuario);
      final perfil = await AuthService().getPerfil(_idUsuario);
      setState(() {
        _viagens = lista;
        _viagemAtivaId = perfil.viagemAtivaId;
        _premium = perfil.premium;
        _anoFiltro ??= DateTime.now().year;
        _erroCarregar = null;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _erroCarregar = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  /// Convite para viagem compartilhada — recurso Premium (v8). A
  /// checagem definitiva de dono/premium é feita na Edge Function
  /// "convidar-viagem"; aqui só evita a chamada óbvia quando dá pra ver
  /// de cara que não vai funcionar (conta não é Premium).
  Future<void> _convidar(Viagem viagem) async {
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
        title: Text('Convidar para "${viagem.nome}"'),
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
        .convidarParaViagem(viagem.idViagem!, emailCtrl.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(resultado['mensagem'] ?? ''),
      backgroundColor: resultado['code'] == 200 ? kPrimaryColor : Colors.red,
    ));
  }

  Future<void> _definirComoAtiva(Viagem viagem) async {
    // Tocar de novo na viagem já ativa desmarca (volta ao modo automático).
    final novaAtiva =
        _viagemAtivaId == viagem.idViagem ? null : viagem.idViagem;
    final anterior = _viagemAtivaId;
    setState(() => _viagemAtivaId = novaAtiva);
    final ok = await ViagemService().definirViagemAtiva(_idUsuario, novaAtiva);
    if (!mounted) return;
    if (!ok) {
      // Migração v4 do banco ainda não foi aplicada — desfaz a mudança
      // visual e avisa, em vez de deixar a tela "mentindo".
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
          ? '"${viagem.nome}" definida como viagem ativa no dashboard'
          : 'Viagem ativa voltou a ser escolhida automaticamente'),
      backgroundColor: kPrimaryColor,
    ));
  }

  Future<void> _confirmarRemocao(Viagem viagem) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover Viagem'),
        content: Text(
            'Deseja remover "${viagem.nome}"? Todas as despesas serão removidas.'),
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
    // DEF-04: mesmo ajuste feito em despesas_screen.dart — sem
    // try/catch aqui, uma falha em remover() virava só um erro de
    // console (sem feedback ao usuário) e _carregar() nunca rodava,
    // deixando a viagem removida ainda visível até um reload manual.
    try {
      await ViagemService().remover(viagem.idViagem!);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Não foi possível remover a viagem agora: ${e.toString().replaceFirst('Exception: ', '')}'),
            backgroundColor: Colors.red));
      }
    } finally {
      await _carregar();
    }
  }

  /// Ano da data de início de uma viagem (formato 'YYYY-MM-DD' vindo do
  /// Postgres) — null se a data vier vazia/inválida.
  int? _anoDe(String data) {
    try {
      return DateTime.parse(data).year;
    } catch (_) {
      return null;
    }
  }

  /// Anos que aparecem no seletor do filtro: todo ano com pelo menos uma
  /// viagem, mais o ano atual (garante que ele sempre apareça como opção,
  /// mesmo sem nenhuma viagem cadastrada ainda nele), do mais recente
  /// para o mais antigo.
  List<int> _anosDisponiveis() {
    final anos = <int>{DateTime.now().year};
    for (final v in _viagens) {
      final ano = _anoDe(v.dataInicio);
      if (ano != null) anos.add(ano);
    }
    final lista = anos.toList()..sort((a, b) => b.compareTo(a));
    return lista;
  }

  // No modo "tela cheia" (LayoutPreferenceService) o card pode ficar
  // bem mais largo que no modo compacto -- uma altura FIXA nesse caso
  // faria o BoxFit.cover ampliar a foto bem além da resolução original
  // e cortar a maior parte dela (o problema original da v36). Por isso
  // aqui a altura vira proporcional à largura (AspectRatio) nesse modo;
  // no modo compacto (padrão) continua a altura fixa de sempre, já
  // testada e aprovada no mobile.
  Widget _buildFotoViagem(Viagem v) {
    final conteudo = v.fotoUrl != null && v.fotoUrl!.isNotEmpty
        ? Image.network(
            v.fotoUrl!,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _placeholderFoto(semMoldura: true),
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
        : _placeholderFoto(semMoldura: true);

    if (LayoutPreferenceService.telaCheia.value) {
      return AspectRatio(aspectRatio: 16 / 9, child: conteudo);
    }
    return SizedBox(height: 140, width: double.infinity, child: conteudo);
  }

  Widget _placeholderFoto({bool semMoldura = false}) {
    final icone = const Center(
      child: Icon(Icons.flight_takeoff, size: 52, color: kPrimaryColor),
    );
    final caixa = Container(
      decoration: BoxDecoration(
        color: kPrimaryColor.withValues(alpha: 0.15),
      ),
      child: icone,
    );
    // Quando chamado de dentro de _buildFotoViagem (que já decide a
    // altura/AspectRatio externamente), não aninha outra altura fixa
    // aqui -- só quando usado isoladamente (fallback antigo).
    if (semMoldura) return caixa;
    return SizedBox(height: 140, width: double.infinity, child: caixa);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        title: const Text('Minhas viagens',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: kTextDark,
        elevation: 0,
        actions: [
          PopupMenuButton<int>(
            tooltip: 'Filtrar por ano',
            // RF: PopupMenuButton<T> não permite usar `null` como valor
            // de um item -- internamente, selecionar um item com
            // value:null e simplesmente fechar o menu sem escolher nada
            // dão o mesmo resultado (null), e o Flutter trata os dois
            // casos como "cancelado" (onSelected nunca é chamado). Por
            // isso "Todos os anos" usava value:null e clicar nele não
            // fazia nada. Agora usa um valor sentinela (0, que nunca é
            // um ano real de viagem) só dentro deste PopupMenuButton,
            // convertido de/para o `_anoFiltro` (int?) na borda.
            initialValue: _anoFiltro ?? 0,
            onSelected: (ano) =>
                setState(() => _anoFiltro = ano == 0 ? null : ano),
            itemBuilder: (ctx) => [
              const PopupMenuItem<int>(
                  value: 0, child: Text('Todos os anos')),
              const PopupMenuDivider(),
              ..._anosDisponiveis().map(
                (ano) => PopupMenuItem<int>(
                  value: ano,
                  child: Text('$ano'),
                ),
              ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.calendar_month,
                      size: 18, color: kTextDark),
                  const SizedBox(width: 4),
                  Text(
                    _anoFiltro?.toString() ?? 'Todos',
                    style: const TextStyle(
                        color: kTextDark, fontWeight: FontWeight.w600),
                  ),
                  const Icon(Icons.arrow_drop_down, color: kTextDark),
                ],
              ),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: kPrimaryColor))
          // v9: diferencia "deu erro ao carregar" de "não tem viagem"
          // -- antes os dois casos mostravam exatamente a mesma tela,
          // escondendo problemas reais do banco (ex.: RLS quebrada)
          // atrás de uma mensagem de lista vazia.
          : _erroCarregar != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline,
                          size: 60, color: kAlertRust),
                      const SizedBox(height: 12),
                      const Text('Não foi possível carregar suas viagens',
                          style: TextStyle(color: kTextGrey)),
                      const SizedBox(height: 4),
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(_erroCarregar!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: kTextGrey, fontSize: 12)),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _carregar,
                        child: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                )
              : _viagens.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.luggage, size: 60, color: kTextGrey),
                      SizedBox(height: 12),
                      Text('Nenhuma viagem cadastrada',
                          style: TextStyle(color: kTextGrey)),
                    ],
                  ),
                )
              : Builder(builder: (context) {
                  final viagensFiltradas = _anoFiltro == null
                      ? _viagens
                      : _viagens
                          .where((v) => _anoDe(v.dataInicio) == _anoFiltro)
                          .toList();

                  if (viagensFiltradas.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.event_busy,
                              size: 60, color: kTextGrey),
                          const SizedBox(height: 12),
                          Text('Nenhuma viagem em $_anoFiltro',
                              style: const TextStyle(color: kTextGrey)),
                          const SizedBox(height: 4),
                          const Text('Toque no ano no topo para ver outro período',
                              style:
                                  TextStyle(color: kTextGrey, fontSize: 12)),
                        ],
                      ),
                    );
                  }

                  return RefreshIndicator(
                    onRefresh: _carregar,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: viagensFiltradas.length,
                      itemBuilder: (ctx, i) {
                        final v = viagensFiltradas[i];
                      final ativa = _viagemAtivaId == v.idViagem;
                      final souDono = v.idUsuario == _idUsuario;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: ativa
                              ? Border.all(color: kAccentGold, width: 2)
                              : null,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        // v39: tocar na viagem abre o perfil dela (foto,
                        // dados e despesas -- ver viagem_detalhe_screen.dart)
                        // em vez de não fazer nada como antes. ClipRRect
                        // (não InkWell/Material puro) porque o card já tem
                        // cantos arredondados -- sem o Clip, o efeito de
                        // toque (splash/highlight) vazava quadrado por
                        // cima dos cantos.
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            onTap: () async {
                              // O valor de retorno (bool?) só indica que a
                              // viagem foi removida de dentro do perfil --
                              // de qualquer forma, recarrega a lista:
                              // tanto a remoção quanto uma edição ou uma
                              // despesa nova/editada lá dentro podem ter
                              // mudado o que aparece aqui (nome, foto,
                              // gasto total, %).
                              await Navigator.push<bool?>(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          ViagemDetalheScreen(viagem: v)));
                              _carregar();
                            },
                            child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Foto
                            Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(16)),
                                  child: _buildFotoViagem(v),
                                ),
                                if (ativa)
                                  Positioned(
                                    top: 10,
                                    left: 10,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: kAccentGold,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: const Text('Ativa no dashboard',
                                          style: TextStyle(
                                              color: kPrimaryColor,
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold)),
                                    ),
                                  ),
                                if (!souDono)
                                  Positioned(
                                    top: 10,
                                    right: 10,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: kPrimaryLight,
                                        borderRadius:
                                            BorderRadius.circular(999),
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
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(v.nome,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16)),
                                      ),
                                      Row(
                                        children: [
                                          IconButton(
                                            icon: Icon(
                                                ativa
                                                    ? Icons.star
                                                    : Icons.star_border,
                                                color: kAccentGold,
                                                size: 22),
                                            tooltip: ativa
                                                ? 'Remover como viagem ativa'
                                                : 'Definir como viagem ativa',
                                            onPressed: () =>
                                                _definirComoAtiva(v),
                                          ),
                                          // Convidar, editar e remover são
                                          // exclusivos do dono da viagem —
                                          // um membro convidado só vê e
                                          // registra despesas (ver RLS em
                                          // migracao_v8.sql).
                                          if (souDono) ...[
                                            IconButton(
                                              icon: const Icon(
                                                  Icons.person_add_alt,
                                                  color: kPrimaryLight,
                                                  size: 20),
                                              tooltip: 'Convidar para a viagem',
                                              onPressed: () => _convidar(v),
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.edit,
                                                  color: kPrimaryColor,
                                                  size: 20),
                                              onPressed: () async {
                                                final dataInicio =
                                                    await Navigator.push<
                                                        String?>(
                                                        context,
                                                        MaterialPageRoute(
                                                            builder: (_) =>
                                                                NovaViagemScreen(
                                                                    viagem:
                                                                        v)));
                                                // DEF (v9): garante que a
                                                // viagem editada continua
                                                // visível mesmo se a data
                                                // tiver mudado de ano e o
                                                // filtro estiver em outro
                                                // ano que não o dela.
                                                final ano = dataInicio != null
                                                    ? _anoDe(dataInicio)
                                                    : null;
                                                if (ano != null) {
                                                  _anoFiltro = ano;
                                                }
                                                _carregar();
                                              },
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.delete,
                                                  color: Colors.red, size: 20),
                                              onPressed: () =>
                                                  _confirmarRemocao(v),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                  Text(v.destino,
                                      style:
                                          const TextStyle(color: kTextGrey)),
                                  Text('${v.dataInicio} · ${v.dataFim}',
                                      style: const TextStyle(
                                          color: kTextGrey, fontSize: 12)),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Gasto total: ${formatarMoeda(v.totalGasto, v.moedaLocal)}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 4),
                                  LinearProgressIndicator(
                                    value: (v.percentualGasto / 100)
                                        .clamp(0.0, 1.0),
                                    backgroundColor: Colors.grey[200],
                                    color: v.percentualGasto > 100
                                        ? kAlertRust
                                        : kPrimaryColor,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  Text(
                                      '${v.percentualGasto}% do orçamento',
                                      style: const TextStyle(
                                          color: kTextGrey, fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                }),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final dataInicio = await Navigator.push<String?>(
              context,
              MaterialPageRoute(
                  builder: (_) => const NovaViagemScreen()));
          // DEF (v9): antes, uma viagem recém-cadastrada podia "sumir"
          // sem explicação se o filtro por ano (v22) estivesse num ano
          // diferente do da viagem nova -- ela era salva normalmente,
          // só não aparecia na lista por causa do filtro. Agora o
          // filtro muda pro ano da viagem recém-criada, garantindo que
          // ela apareça na hora.
          final ano = dataInicio != null ? _anoDe(dataInicio) : null;
          if (ano != null) {
            _anoFiltro = ano;
          }
          _carregar();
        },
        backgroundColor: kPrimaryColor,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}
