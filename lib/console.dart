import 'dart:io';
import 'models.dart';

// =============================================================================
// Leitura de dados do teclado.
// Regra geral: Enter vazio devolve null (o menu usa isso para cancelar ou para
// manter o valor atual). Valor digitado errado NUNCA vira um valor padrão
// escondido: a pergunta é repetida até vir um valor válido.
// =============================================================================

// Lê uma linha, sem espaços nas pontas. Devolve null se a entrada acabou.
String? lerTexto(String rotulo) {
  stdout.write(rotulo);
  return stdin.readLineSync()?.trim();
}

// Igual a [lerTexto], mas Enter vazio também devolve null.
String? lerCampo(String rotulo) {
  final texto = lerTexto(rotulo);
  return (texto == null || texto.isEmpty) ? null : texto;
}

// Inteiro maior ou igual a [minimo].
int? lerInteiro(String rotulo, {int minimo = 1, String acaoVazio = "cancelar"}) {
  while (true) {
    final texto = lerCampo(rotulo);
    if (texto == null) return null;
    final valor = int.tryParse(texto);
    if (valor != null && valor >= minimo) return valor;
    print(
      "   ⚠️ Digite um número inteiro a partir de $minimo "
      "(ou Enter para $acaoVazio).",
    );
  }
}

// Número decimal (aceita vírgula ou ponto: 12,50 ou 12.50).
double? lerDecimal(
  String rotulo, {
  double minimo = 0,
  String acaoVazio = "cancelar",
}) {
  while (true) {
    final texto = lerCampo(rotulo);
    if (texto == null) return null;
    final valor = double.tryParse(texto.replaceAll(',', '.'));
    if (valor != null && !valor.isNaN && !valor.isInfinite && valor >= minimo) {
      return valor;
    }
    print(
      "   ⚠️ Valor inválido. Use um número a partir de "
      "${minimo.toStringAsFixed(2).replaceAll('.', ',')}, ex: 12,50 "
      "(ou Enter para $acaoVazio).",
    );
  }
}

/// Resposta s/n. Enter vazio devolve null.
bool? lerSimNao(String rotulo) {
  while (true) {
    final texto = lerCampo(rotulo)?.toLowerCase();
    if (texto == null) return null;
    if (texto == 's' || texto == 'sim') return true;
    if (texto == 'n' || texto == 'nao' || texto == 'não') return false;
    print("   ⚠️ Responda s ou n.");
  }
}

final RegExp _formatoBr = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$');
final RegExp _formatoIso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');

DateTime? _montarData(int ano, int mes, int dia) {
  final data = DateTime(ano, mes, dia);
  // DateTime "conserta" datas impossíveis (31/02 vira 03/03). Aqui isso é erro.
  if (data.year != ano || data.month != mes || data.day != dia) return null;
  return data;
}

/// Converte "DD/MM/AAAA" ou "AAAA-MM-DD" em data. Devolve null se for inválida.
DateTime? converterData(String texto) {
  final br = _formatoBr.firstMatch(texto);
  if (br != null) {
    return _montarData(
      int.parse(br.group(3)!),
      int.parse(br.group(2)!),
      int.parse(br.group(1)!),
    );
  }
  final iso = _formatoIso.firstMatch(texto);
  if (iso != null) {
    return _montarData(
      int.parse(iso.group(1)!),
      int.parse(iso.group(2)!),
      int.parse(iso.group(3)!),
    );
  }
  return null;
}

// Data válida (DD/MM/AAAA ou AAAA-MM-DD). Pergunta de novo se for inválida.
DateTime? lerData(String rotulo, {String acaoVazio = "cancelar"}) {
  while (true) {
    final texto = lerCampo(rotulo);
    if (texto == null) return null;
    final data = converterData(texto);
    if (data != null) return data;
    print(
      "   ⚠️ Data inválida. Use DD/MM/AAAA, ex: 15/03/2026 "
      "(ou Enter para $acaoVazio).",
    );
  }
}

// Mostra uma lista vinda do banco e devolve o ID escolhido (só aceita IDs
// que existem na lista).
int? escolherOpcao(
  String titulo,
  List<OpcaoCadastro> opcoes, {
  String acaoVazio = "cancelar",
  String rotulo = "ID: ",
  bool mostrarLista = true,
}) {
  if (opcoes.isEmpty) {
    print("⚠️ Nenhum registro encontrado para: $titulo");
    return null;
  }
  if (mostrarLista) {
    print(titulo);
    for (final opcao in opcoes) {
      print("   $opcao");
    }
  }
  final idsValidos = {for (final opcao in opcoes) opcao.id};
  while (true) {
    final id = lerInteiro(rotulo, acaoVazio: acaoVazio);
    if (id == null) return null;
    if (idsValidos.contains(id)) return id;
    print("   ⚠️ O ID $id não está na lista.");
  }
}

// Mostra uma lista numerada de textos fixos e devolve o texto escolhido.
String? escolherTexto(
  String titulo,
  List<String> opcoes, {
  String acaoVazio = "cancelar",
}) {
  print(titulo);
  for (var i = 0; i < opcoes.length; i++) {
    print("   ${i + 1} - ${opcoes[i]}");
  }
  while (true) {
    final numero = lerInteiro("Opção: ", acaoVazio: acaoVazio);
    if (numero == null) return null;
    if (numero <= opcoes.length) return opcoes[numero - 1];
    print("   ⚠️ Escolha um número de 1 a ${opcoes.length}.");
  }
}
