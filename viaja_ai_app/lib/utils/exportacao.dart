import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/despesa.dart';
import 'package:excel/excel.dart';

/// DEF-03: o nome da chave de um arquivo no Supabase Storage só aceita
/// caracteres seguros (ASCII), mas o nome da viagem digitado pelo
/// usuário pode ter acentuação (ex.: "Gravatá", "São Paulo"). Antes,
/// `_exportar()` só trocava espaços por "_" e deixava a acentuação como
/// estava, o que o Storage rejeitava com "StorageException ...
/// InvalidKey" assim que a viagem tinha algum caractere acentuado no
/// nome — exportar uma viagem sem acento, coincidentemente, sempre
/// funcionou, por isso o defeito passou despercebido até os testes.
///
/// Esta função normaliza o nome da viagem para um nome de arquivo
/// seguro: troca as letras acentuadas comuns do português pelas
/// equivalentes sem acento, troca qualquer espaço por "_", remove
/// qualquer outro caractere que não seja letra ASCII/dígito/"_"/"-", e
/// garante que o resultado nunca fique vazio.
// Mapa explícito caractere-a-caractere (em vez de duas strings
// paralelas por índice, fácil de desalinhar por engano) das letras
// acentuadas comuns do português/espanhol para as equivalentes sem
// acento.
const Map<String, String> _mapaSemAcento = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a',
  'Á': 'A', 'À': 'A', 'Â': 'A', 'Ã': 'A', 'Ä': 'A',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'É': 'E', 'È': 'E', 'Ê': 'E', 'Ë': 'E',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'Í': 'I', 'Ì': 'I', 'Î': 'I', 'Ï': 'I',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'Ó': 'O', 'Ò': 'O', 'Ô': 'O', 'Õ': 'O', 'Ö': 'O',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'Ú': 'U', 'Ù': 'U', 'Û': 'U', 'Ü': 'U',
  'ç': 'c', 'Ç': 'C',
  'ñ': 'n', 'Ñ': 'N',
};

final RegExp _caractereSeguro = RegExp(r'^[A-Za-z0-9_-]$');

String sanitizarNomeArquivo(String nome) {
  final semEspacos = nome.trim().replaceAll(RegExp(r'\s+'), '_');

  final buffer = StringBuffer();
  for (final codeUnit in semEspacos.runes) {
    final char = String.fromCharCode(codeUnit);
    final substituto = _mapaSemAcento[char];
    if (substituto != null) {
      buffer.write(substituto);
    } else if (_caractereSeguro.hasMatch(char)) {
      buffer.write(char);
    }
    // qualquer outro caractere (emoji, pontuação, outros acentos) é
    // simplesmente descartado do nome do arquivo.
  }

  final resultado = buffer.toString();
  return resultado.isEmpty ? 'viagem' : resultado;
}

/// RF23 — Gera um CSV (compatível com Excel/Google Sheets/LibreOffice) a
/// partir de uma lista de despesas, para prestação de contas da viagem.
String gerarCsvDespesas(List<Despesa> despesas, String moedaLocal) {
  final linhas = StringBuffer();
  // ponto-e-vírgula como separador: abre corretamente no Excel em pt-BR
  // sem precisar de configuração extra de importação.
  linhas.writeln('Data;Descrição;Categoria;Forma de pagamento;Valor ($moedaLocal)');

  String escapar(String texto) {
    final semAspas = texto.replaceAll('"', '""');
    return semAspas.contains(';') || semAspas.contains('"')
        ? '"$semAspas"'
        : semAspas;
  }

  for (final d in despesas) {
    final valorFormatado = d.valor.toStringAsFixed(2).replaceAll('.', ',');
    linhas.writeln([
      escapar(d.data),
      escapar(d.descricao),
      escapar(d.categoria ?? ''),
      escapar(d.formaPagamento),
      valorFormatado,
    ].join(';'));
  }

  final total = despesas.fold<double>(0, (soma, d) => soma + d.valor);
  linhas.writeln();
  linhas.writeln('Total;;;;${total.toStringAsFixed(2).replaceAll('.', ',')}');

  return linhas.toString();
}


/// RF23 (v27) — Gera um Excel (.xlsx) de verdade a partir das despesas,
/// com os mesmos dados do CSV acima.
///
/// Criada depois de um relato de "caracteres especiais bugados" no CSV
/// exportado: testando direto (uma despesa nova com acento, exportando
/// e conferindo os bytes do arquivo que realmente fica salvo no
/// Storage), o CSV em si estava correto — BOM + UTF-8 intactos, acentos
/// certos. O problema é o app Google Planilhas no celular: ao abrir um
/// .csv local, ele não respeita a marca BOM de UTF-8 (diferente da
/// versão web do Google Planilhas) e arrisca mostrar "ç" como "Ã§" etc.
/// Um .xlsx não tem essa ambiguidade — o texto fica guardado como UTF-8
/// dentro do XML do próprio arquivo, então não há nada para "adivinhar"
/// na hora de abrir, em nenhum app.
Uint8List gerarXlsxDespesas(List<Despesa> despesas, String moedaLocal) {
  final excel = Excel.createExcel();
  const nomeAba = 'Despesas';
  excel.rename(excel.getDefaultSheet()!, nomeAba);
  final sheet = excel[nomeAba];

  sheet.appendRow([
    TextCellValue('Data'),
    TextCellValue('Descrição'),
    TextCellValue('Categoria'),
    TextCellValue('Forma de pagamento'),
    TextCellValue('Valor ($moedaLocal)'),
  ]);

  for (final d in despesas) {
    sheet.appendRow([
      TextCellValue(d.data),
      TextCellValue(d.descricao),
      TextCellValue(d.categoria ?? ''),
      TextCellValue(d.formaPagamento),
      DoubleCellValue(d.valor),
    ]);
  }

  final total = despesas.fold<double>(0, (soma, d) => soma + d.valor);
  sheet.appendRow([
    TextCellValue('Total'),
    TextCellValue(''),
    TextCellValue(''),
    TextCellValue(''),
    DoubleCellValue(total),
  ]);

  final bytes = excel.save();
  return Uint8List.fromList(bytes ?? <int>[]);
}

/// Exportação em PDF (recurso Premium, v8) — mesma informação do CSV
/// (RF23), só que formatada como relatório para imprimir/anexar numa
/// prestação de contas, sem precisar abrir numa planilha.
Future<Uint8List> gerarPdfDespesas(
  List<Despesa> despesas,
  String moedaLocal, {
  String nomeViagem = '',
}) async {
  final doc = pw.Document();
  final total = despesas.fold<double>(0, (soma, d) => soma + d.valor);

  final linhas = despesas
      .map((d) => [
            d.data,
            d.descricao,
            d.categoria ?? '',
            d.formaPagamento,
            d.valor.toStringAsFixed(2),
          ])
      .toList();

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (context) => [
        pw.Header(
          level: 0,
          text: nomeViagem.isNotEmpty ? 'Despesas — $nomeViagem' : 'Despesas',
        ),
        pw.Table.fromTextArray(
          headers: [
            'Data',
            'Descrição',
            'Categoria',
            'Forma de pagamento',
            'Valor ($moedaLocal)',
          ],
          data: linhas,
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          cellAlignment: pw.Alignment.centerLeft,
          columnWidths: const {
            0: pw.FlexColumnWidth(1.4),
            1: pw.FlexColumnWidth(3),
            2: pw.FlexColumnWidth(1.6),
            3: pw.FlexColumnWidth(2),
            4: pw.FlexColumnWidth(1.4),
          },
        ),
        pw.SizedBox(height: 14),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Total: ${total.toStringAsFixed(2)} $moedaLocal',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13),
          ),
        ),
      ],
    ),
  );

  return doc.save();
}
