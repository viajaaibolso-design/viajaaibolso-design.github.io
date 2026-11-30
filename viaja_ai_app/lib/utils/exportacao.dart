import '../models/despesa.dart';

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
