import 'package:flutter/material.dart';
import '../constants.dart';
import '../widgets/responsive_body.dart';

/// RF07 — Tela própria com o conteúdo real dos Termos de Uso e da
/// Política de Privacidade (antes era só um texto estático no Cadastro,
/// sem tela e sem conteúdo de fato). Também atende à RNF14 (LGPD), ao
/// deixar explícito quais dados são coletados e para quê.
///
/// Aviso: este texto foi redigido para fins do projeto acadêmico
/// (TCC) do ViajAí Bolso. Antes de um lançamento real/comercial do app,
/// vale ter esse conteúdo revisado por um profissional da área jurídica.
class TermosScreen extends StatelessWidget {
  const TermosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveBody(
      child: Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        title: const Text('Termos de Uso e Privacidade',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: kTextDark,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            _Secao(
              titulo: '1. Sobre o app',
              corpo:
                  'O ViajAí Bolso é um aplicativo para controle e gestão visual de gastos em '
                  'viagens. Ele foi desenvolvido como projeto acadêmico (Trabalho de Conclusão '
                  'de Curso de Análise e Desenvolvimento de Sistemas) e é oferecido sem fins '
                  'comerciais. Ao criar uma conta ou usar o app, você concorda com estes termos.',
            ),
            _Secao(
              titulo: '2. Quais dados coletamos',
              corpo:
                  'Dados da conta: e-mail e senha (a senha é protegida e não fica visível para '
                  'a equipe).\n\n'
                  'Dados de uso: viagens cadastradas, orçamentos, despesas e categorias.\n\n'
                  'Conversas com o Agente de vIAgens: as mensagens que você envia e as '
                  'respostas recebidas.\n\n'
                  'Arquivos enviados por você, como foto de perfil, foto de capa das viagens e '
                  'comprovantes de despesas.\n\n'
                  'Não coletamos dados bancários, números de cartão nem sua localização.',
            ),
            _Secao(
              titulo: '3. Para que usamos os dados',
              corpo:
                  'Usamos os dados para: criar e manter sua conta; mostrar suas viagens, '
                  'despesas e gráficos de orçamento; gerar respostas e roteiros com o Agente de '
                  'vIAgens; converter valores entre moedas; e melhorar o funcionamento do '
                  'app.\n\n'
                  'Não vendemos seus dados e não os usamos para publicidade.',
            ),
            _Secao(
              titulo: '4. Onde os dados ficam guardados e com quem são compartilhados',
              corpo:
                  'Seus dados ficam armazenados no Supabase, um serviço de banco de dados e '
                  'autenticação. O acesso é protegido por regras de segurança que permitem que '
                  'cada usuário veja apenas os seus próprios registros.\n\n'
                  'As mensagens enviadas ao Agente de vIAgens são processadas pelo Google '
                  'Gemini (serviço de inteligência artificial) para gerar as respostas. Evite '
                  'escrever dados sensíveis, como documentos, senhas ou dados bancários, no '
                  'chat.\n\n'
                  'A conversão de moedas usa a API pública e gratuita ExchangeRate-API '
                  '(open.er-api.com) como serviço externo de cotação. Nessa consulta são '
                  'enviadas apenas as moedas e os valores, sem seus dados pessoais.\n\n'
                  'O app é hospedado no GitHub Pages.\n\n'
                  'Esses serviços têm suas próprias políticas de privacidade.',
            ),
            _Secao(
              titulo: '5. Respostas da inteligência artificial',
              corpo:
                  'O Agente de vIAgens usa IA e pode cometer erros. Preços, tempos de viagem, '
                  'distâncias, documentos exigidos e demais informações são estimativas e devem '
                  'ser conferidos em fontes oficiais antes de você tomar decisões ou fazer '
                  'reservas. O app não se responsabiliza por decisões tomadas com base apenas '
                  'nas respostas da IA.',
            ),
            _Secao(
              titulo: '6. Seus direitos (LGPD)',
              corpo:
                  'Conforme a Lei Geral de Proteção de Dados (Lei nº 13.709/2018), você pode: '
                  'consultar e corrigir seus dados; excluir viagens e despesas a qualquer '
                  'momento; solicitar a exclusão da sua conta e de todos os dados associados; e '
                  'pedir informações sobre como seus dados são tratados.\n\n'
                  'Para exercer esses direitos, entre em contato pelo e-mail informado ao final '
                  'desta página.',
            ),
            _Secao(
              titulo: '7. Por quanto tempo guardamos os dados',
              corpo:
                  'Mantemos seus dados enquanto sua conta estiver ativa. Se você pedir a '
                  'exclusão, os dados serão removidos em até 30 dias.',
            ),
            _Secao(
              titulo: '8. Segurança',
              corpo:
                  'Usamos autenticação, conexão segura (HTTPS) e regras de acesso por usuário. '
                  'Mesmo assim, nenhum sistema é 100% seguro, e você também deve proteger sua '
                  'senha.',
            ),
            _Secao(
              titulo: '9. Regras de uso',
              corpo:
                  'Você concorda em usar o app de forma legal e em não tentar acessar dados de '
                  'outras pessoas nem prejudicar o funcionamento do sistema. Por ser um projeto '
                  'acadêmico, o app pode sofrer mudanças, instabilidades ou ser encerrado sem '
                  'aviso prévio.',
            ),
            _Secao(
              titulo: '10. Alterações neste documento',
              corpo:
                  'Podemos atualizar estes termos. A data da última atualização estará sempre '
                  'ao final desta página.',
            ),
            _Secao(
              titulo: '11. Contato',
              corpo: 'Dúvidas ou pedidos sobre seus dados: viajaaibolso@gmail.com',
            ),
            SizedBox(height: 8),
            Text(
              'Última atualização: dezembro de 2026.',
              style: TextStyle(color: kTextGrey, fontSize: 12.5),
            ),
          ],
        ),
      ),
    ),
    );
  }
}

class _Secao extends StatelessWidget {
  final String titulo;
  final String corpo;
  const _Secao({required this.titulo, required this.corpo});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo,
              style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: kPrimaryColor)),
          const SizedBox(height: 6),
          Text(corpo,
              style: const TextStyle(
                  fontSize: 13.5, height: 1.5, color: kTextDark)),
        ],
      ),
    );
  }
}
