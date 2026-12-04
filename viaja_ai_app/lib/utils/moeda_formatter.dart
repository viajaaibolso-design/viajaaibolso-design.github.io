import 'package:flutter/services.dart';

/// Máscara de campo monetário: formata a digitação ao vivo como
/// "1.234,56" (ponto como separador de milhar, vírgula como separador
/// decimal, sempre com duas casas) -- o padrão brasileiro, e o mesmo em
/// todo campo de dinheiro do app. Os dígitos entram da direita pra
/// esquerda (como numa calculadora/caixa registradora): digitar "150"
/// dá "1,50", continuar digitando "0" dá "15,00", e assim por diante.
///
/// Isso evita o erro de digitar o valor com vírgula (padrão BR) num
/// campo que só esperava ponto decimal pro double.tryParse -- antes
/// disso, um valor digitado como "150,00" falhava silenciosamente e
/// virava R\$ 0,00 sem nenhum aviso.
class MoedaInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digitos = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitos.isEmpty) {
      return const TextEditingValue(text: '');
    }
    final valor = int.parse(digitos) / 100;
    final texto = _formatarValor(valor);
    return TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
  }
}

String _formatarValor(double valor) {
  final inteiro = valor.floor();
  final centavos =
      ((valor - inteiro) * 100).round().toString().padLeft(2, '0');
  final milhares = inteiro
      .toString()
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
  return '$milhares,$centavos';
}

/// Converte o texto mascarado (ex.: "1.234,56") de volta para um double
/// (1234.56). Usar sempre no lugar de double.tryParse nos campos que
/// usam MoedaInputFormatter, já que o formato aqui é o brasileiro
/// (vírgula decimal, ponto de milhar) e double.tryParse só entende ponto
/// decimal.
double moedaParaDouble(String texto) {
  final limpo = texto.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(limpo) ?? 0;
}

/// Formata um valor numérico já existente (ex.: ao abrir uma tela de
/// edição) no mesmo padrão mascarado usado durante a digitação, pra
/// pré-preencher o campo de forma consistente.
String doubleParaMoedaMascarada(double valor) => _formatarValor(valor);
