import 'dart:convert';
import 'dart:io';

import 'package:projeto_mysql/console.dart';
import 'package:projeto_mysql/database.dart';
import 'package:projeto_mysql/estoque_dao.dart';
import 'package:projeto_mysql/models.dart';

/// Lançada quando o usuário aperta Enter num campo obrigatório: cancela a
/// operação atual e volta para o menu, sem gravar nada.
class _Cancelado implements Exception {
  const _Cancelado();
}

/// Devolve o valor ou cancela a operação se ele for null (Enter vazio).
T _exigir<T>(T? valor) => valor ?? (throw const _Cancelado());

/// Aplica uma alteração em um campo. Se o valor digitado for inválido,
/// mostra o motivo e mantém o valor anterior, sem derrubar a edição.
void _tentarAplicar(void Function() alteracao) {
  try {
    alteracao();
  } on ValidacaoException catch (e) {
    print("   ⚠️ ${e.mensagem} (valor anterior mantido)");
  }
}

String _reais(double valor) =>
    "R\$ ${valor.toStringAsFixed(2).replaceAll('.', ',')}";

Future<void> main() async {
  final estoqueDao = EstoqueDao();

  print("=============================================================");
  print("   VALOTO SAÚDE & BEM-ESTAR - GESTÃO DE INSUMOS DE DIABETES  ");
  print("=============================================================");

  if (!await Database.testarConexao()) {
    print("Encerrando: sem conexão com o banco de dados.");
    exit(1);
  }

  var executando = true;
  while (executando) {
    print("\n--- MENU DE CONTROLE DE ESTOQUE ---");
    print("1. Cadastrar Novo Produto");
    print("2. Listar Produtos Cadastrados");
    print("3. Registrar ENTRADA de Lote (Compra/Reposição)");
    print("4. Registrar VENDA");
    print("5. Registrar SAÍDA por Perda ou Ajuste (Vencimento/Danificado/Ajuste)");
    print("6. Relatório de Lotes e Validades");
    print("7. Atualizar Produto");
    print("8. Deletar Produto");
    print("9. Exportar Catálogo e Lotes (JSON)");
    print("0. Sair");

    final opcao = lerTexto("Escolha uma opção: ");
    if (opcao == null) break; // entrada encerrada

    try {
      switch (opcao) {
        case '1':
          await _cadastrarProduto(estoqueDao);
        case '2':
          await _listarProdutos(estoqueDao);
        case '3':
          await _registrarEntrada(estoqueDao);
        case '4':
          await _registrarVenda(estoqueDao);
        case '5':
          await _registrarSaida(estoqueDao);
        case '6':
          await estoqueDao.relatorioLotes();
        case '7':
          await _atualizarProduto(estoqueDao);
        case '8':
          await _deletarProduto(estoqueDao);
        case '9':
          await _exportarJson(estoqueDao);
        case '0':
          executando = false;
          print("\nEncerrando o sistema VALOTO SAÚDE & BEM-ESTAR... Até logo!");
        default:
          print("❌ Opção inválida.");
      }
    } on _Cancelado {
      print("↩️ Operação cancelada. Nada foi gravado.");
    }
  }
}

// -----------------------------------------------------------------------------
// 1. Cadastro de produto
// -----------------------------------------------------------------------------
Future<void> _cadastrarProduto(EstoqueDao dao) async {
  print("\n--- CADASTRO DE NOVO PRODUTO ---");
  print("(Enter em qualquer campo cancela o cadastro)");

  final nome = _exigir(lerCampo("Nome do produto (ex: Insulina NPH 100UI/ml): "));
  final idCat = _exigir(escolherOpcao("Categorias:", await dao.listarCategorias()));
  final idForn = _exigir(
    escolherOpcao("Fornecedores:", await dao.listarFornecedores()),
  );
  final tipo = _exigir(escolherTexto("Tipo:", Produto.tiposPermitidos));
  final receita = _exigir(lerSimNao("Exige receita? (s/n): "));
  final custo = _exigir(lerDecimal("Preço de custo (R\$): "));
  final venda = _exigir(lerDecimal("Preço de venda (R\$): ", minimo: 0.01));

  try {
    // O construtor valida todos os campos.
    final p = Produto(
      idCategoria: idCat,
      idFornecedor: idForn,
      nome: nome,
      tipo: tipo,
      exigeReceita: receita,
      precoCusto: custo,
      precoVenda: venda,
    );
    print(
      "Margem de lucro: ${p.margemPercentual.toStringAsFixed(1)}% "
      "(lucro de ${_reais(p.lucroUnitario)} por unidade)",
    );
    await dao.cadastrarProduto(p);
  } on ValidacaoException catch (e) {
    print("❌ ${e.mensagem} Operação cancelada.");
  }
}

// -----------------------------------------------------------------------------
// 2. Catálogo
// -----------------------------------------------------------------------------
Future<void> _listarProdutos(EstoqueDao dao) async {
  print("\n--- CATÁLOGO DE PRODUTOS ---");
  final prods = await dao.buscarProdutos();
  if (prods.isEmpty) {
    print("Nenhum produto cadastrado.");
  } else {
    for (final p in prods) {
      print(p);
    }
  }
}

// -----------------------------------------------------------------------------
// 3. Entrada de lote
// -----------------------------------------------------------------------------
Future<void> _registrarEntrada(EstoqueDao dao) async {
  print("\n--- ENTRADA DE LOTE DE ESTOQUE ---");
  print("(Enter em qualquer campo cancela a entrada)");

  final produtos = await dao.buscarProdutos();
  final idProd = _exigir(
    escolherOpcao("Produtos:", [
      for (final p in produtos) OpcaoCadastro(p.idProduto!, p.nome),
    ], rotulo: "ID do produto: "),
  );
  final numLote = _exigir(lerCampo("Número do lote: "));
  final dtFab = _exigir(lerData("Data de fabricação (DD/MM/AAAA): "));
  final dtVal = _exigir(lerData("Data de validade (DD/MM/AAAA): "));
  final qtd = _exigir(lerInteiro("Quantidade recebida: "));
  final motivo = _exigir(
    escolherTexto("Motivo da entrada:", MotivosMovimentacao.entrada),
  );

  try {
    // O construtor valida número do lote, datas e quantidade.
    final lote = Lote(
      idProduto: idProd,
      numeroLote: numLote,
      dataFabricacao: dtFab,
      dataValidade: dtVal,
      quantidadeAtual: qtd,
    );
    if (lote.estaVencido) {
      print("⚠️ Atenção: este lote já está vencido (${lote.statusValidade}).");
      final confirmar = lerSimNao("Registrar mesmo assim? (s/n): ");
      if (confirmar != true) throw const _Cancelado();
    } else if (lote.venceEmBreve()) {
      print("⚠️ Atenção: ${lote.statusValidade}.");
    }
    await dao.registrarEntrada(lote, motivo);
  } on ValidacaoException catch (e) {
    print("❌ ${e.mensagem} Dados de lote inválidos.");
  }
}

// -----------------------------------------------------------------------------
// 4. Venda (grava vendas + itens_venda + estoque, tudo junto)
// -----------------------------------------------------------------------------
Future<void> _registrarVenda(EstoqueDao dao) async {
  print("\n--- NOVA VENDA ---");

  // Toda venda precisa de um vendedor (id_funcionario é obrigatório no banco).
  final idVendedor = _exigir(
    escolherOpcao(
      "Vendedores:",
      await dao.listarFuncionarios(),
      rotulo: "ID do vendedor: ",
    ),
  );

  final idCliente = escolherOpcao(
    "Clientes:",
    await dao.listarClientes(),
    rotulo: "ID do cliente: ",
    acaoVazio: "vender sem cliente identificado",
  );
  if (idCliente == null) print("   Venda sem cliente identificado.");

  final produtos = await dao.buscarProdutos();
  final produtosPorId = {for (final p in produtos) p.idProduto!: p};
  final opcoesProdutos = [
    for (final p in produtos)
      OpcaoCadastro(
        p.idProduto!,
        "${p.nome} - ${_reais(p.precoVenda)}"
        "${p.exigeReceita ? ' (exige receita)' : ''}",
      ),
  ];

  print("\nProdutos:");
  for (final opcao in opcoesProdutos) {
    print("   $opcao");
  }

  final carrinho = <int, ItemPedido>{};
  while (true) {
    final idProd = escolherOpcao(
      "Produtos:",
      opcoesProdutos,
      rotulo: "\nID do produto (Enter para fechar a venda): ",
      acaoVazio: "fechar a venda",
      mostrarLista: false,
    );
    if (idProd == null) break;
    final produto = produtosPorId[idProd]!;

    if (produto.exigeReceita && !carrinho.containsKey(idProd)) {
      final receitaOk = lerSimNao(
        "   ⚕️ ${produto.nome} exige receita. "
        "A receita foi apresentada e conferida? (s/n): ",
      );
      if (receitaOk != true) {
        print("   Item não incluído (sem receita).");
        continue;
      }
    }

    final qtd = lerInteiro("   Quantidade: ", acaoVazio: "não incluir o item");
    if (qtd == null) continue;

    final noCarrinho = carrinho[idProd]?.quantidade ?? 0;
    final disponivel = await dao.estoqueDisponivel(idProd);
    if (noCarrinho + qtd > disponivel) {
      print(
        "   ⚠️ Estoque dentro da validade: $disponivel unidade(s)"
        "${noCarrinho > 0 ? ' (já há $noCarrinho no carrinho)' : ''}. "
        "Item não incluído.",
      );
      continue;
    }

    carrinho.update(
      idProd,
      (item) => item..somar(qtd),
      ifAbsent: () => ItemPedido(produto, qtd),
    );
    print("   ✔ ${produto.nome}: ${carrinho[idProd]!.quantidade} no carrinho.");
  }

  if (carrinho.isEmpty) throw const _Cancelado();

  print("\n--- RESUMO DA VENDA ---");
  var totalEstimado = 0.0;
  for (final item in carrinho.values) {
    totalEstimado += item.subtotal;
    print("   ${item.quantidade} x ${item.produto.nome} = ${_reais(item.subtotal)}");
  }
  print("   TOTAL: ${_reais(totalEstimado)}");

  final confirmar = lerSimNao("Confirmar venda? (s/n): ");
  if (confirmar != true) throw const _Cancelado();

  final resumo = await dao.registrarVenda(
    idCliente: idCliente,
    idFuncionario: idVendedor,
    itens: carrinho.values.toList(),
  );
  if (resumo != null) {
    for (final linha in resumo.linhas) {
      print("   $linha");
    }
    print("   TOTAL GRAVADO: ${_reais(resumo.total)}");
  }
}

// -----------------------------------------------------------------------------
// 5. Saída por perda ou ajuste
// -----------------------------------------------------------------------------
Future<void> _registrarSaida(EstoqueDao dao) async {
  print("\n--- SAÍDA POR PERDA OU AJUSTE ---");
  print("(Vendas devem ser lançadas na opção 4 para entrarem no faturamento.)");

  final idLote = _exigir(lerInteiro("ID do lote (veja na opção 6): "));
  final qtd = _exigir(lerInteiro("Quantidade de saída: "));
  final motivo = _exigir(
    escolherTexto("Motivo:", MotivosMovimentacao.saidaAvulsa),
  );

  await dao.registrarSaida(idLote, qtd, motivo);
}

// -----------------------------------------------------------------------------
// 7. Atualização de produto
// -----------------------------------------------------------------------------
Future<void> _atualizarProduto(EstoqueDao dao) async {
  print("\n--- ATUALIZAR PRODUTO ---");
  final idAtualizar = _exigir(lerInteiro("ID do produto a atualizar: "));

  final atual = await dao.buscarProdutoPorId(idAtualizar);
  if (atual == null) {
    print("❌ Produto não encontrado.");
    return;
  }
  final produto = atual;

  print("Produto atual: $produto");
  print("(Aperte Enter para manter o valor atual)");

  final novoNome = lerCampo("Nome [${produto.nome}]: ");
  if (novoNome != null) {
    _tentarAplicar(() => produto.nome = novoNome);
  }

  final novaCat = escolherOpcao(
    "Categorias (atual: ${produto.idCategoria}):",
    await dao.listarCategorias(),
    acaoVazio: "manter",
  );
  if (novaCat != null) {
    _tentarAplicar(() => produto.idCategoria = novaCat);
  }

  final novoForn = escolherOpcao(
    "Fornecedores (atual: ${produto.idFornecedor}):",
    await dao.listarFornecedores(),
    acaoVazio: "manter",
  );
  if (novoForn != null) {
    _tentarAplicar(() => produto.idFornecedor = novoForn);
  }

  final novoTipo = escolherTexto(
    "Tipo (atual: ${produto.tipo}):",
    Produto.tiposPermitidos,
    acaoVazio: "manter",
  );
  if (novoTipo != null) {
    _tentarAplicar(() => produto.tipo = novoTipo);
  }

  final novaReceita = lerSimNao(
    "Exige receita? (s/n) [${produto.exigeReceita ? 's' : 'n'}]: ",
  );
  if (novaReceita != null) produto.exigeReceita = novaReceita;

  final novoCusto = lerDecimal(
    "Preço de custo (R\$) [${produto.precoCusto}]: ",
    acaoVazio: "manter",
  );
  if (novoCusto != null) {
    _tentarAplicar(() => produto.precoCusto = novoCusto);
  }

  final novaVenda = lerDecimal(
    "Preço de venda (R\$) [${produto.precoVenda}]: ",
    minimo: 0.01,
    acaoVazio: "manter",
  );
  if (novaVenda != null) {
    _tentarAplicar(() => produto.precoVenda = novaVenda);
  }

  // A regra venda >= custo é conferida pelo DAO antes de gravar.
  await dao.atualizarProduto(produto);
}

// -----------------------------------------------------------------------------
// 8. Exclusão de produto
// -----------------------------------------------------------------------------
Future<void> _deletarProduto(EstoqueDao dao) async {
  print("\n--- DELETAR PRODUTO ---");
  final idDeletar = _exigir(lerInteiro("ID do produto a deletar: "));

  final alvo = await dao.buscarProdutoPorId(idDeletar);
  if (alvo == null) {
    print("❌ Produto não encontrado.");
    return;
  }

  print("Produto selecionado: $alvo");
  if (lerSimNao("Tem certeza que deseja deletar? (s/n): ") == true) {
    await dao.deletarProduto(idDeletar);
  } else {
    throw const _Cancelado();
  }
}

// -----------------------------------------------------------------------------
// 9. Exportação em JSON (coleções de objetos + toMap/toJson)
// -----------------------------------------------------------------------------
Future<void> _exportarJson(EstoqueDao dao) async {
  print("\n--- EXPORTAR CATÁLOGO E LOTES (JSON) ---");

  // Listas de objetos vindas do banco, guardadas em coleções.
  final catalogo = await dao.buscarCatalogo();
  final lotes = await dao.buscarLotes();

  if (catalogo.estaVazia && lotes.estaVazia) {
    print("Nada para exportar.");
    return;
  }

  // Consultas feitas sobre as coleções (sem ir ao banco de novo).
  print("Produtos: ${catalogo.quantidade} | "
      "Margem média: ${catalogo.margemMedia.toStringAsFixed(1)}% | "
      "Exigem receita: ${catalogo.exigemReceita.length}");
  catalogo.contarPorTipo().forEach((tipo, qtd) => print("   $tipo: $qtd"));
  if (!catalogo.estaVazia) {
    final campeao = catalogo.ordenadosPorLucro().first;
    print("   Maior lucro por unidade: ${campeao.nome} "
        "(${_reais(campeao.lucroUnitario)})");
  }
  print("Lotes: ${lotes.quantidade} | Unidades: ${lotes.totalUnidades} | "
      "Vencidos: ${lotes.vencidos.length} | "
      "Vencem em até 30 dias: ${lotes.vencendoEmBreve().length}");

  // Coleções -> Map -> JSON formatado.
  final exportacao = <String, dynamic>{
    'sistema': 'Valoto Saúde & Bem-Estar',
    'gerado_em': DateTime.now().toIso8601String(),
    'catalogo': catalogo.toMap(),
    'lotes': lotes.toMap(),
  };
  final json = const JsonEncoder.withIndent('  ').convert(exportacao);

  final arquivo = File('exportacao_valoto.json');
  try {
    await arquivo.writeAsString(json);
    print("✅ Arquivo gerado: ${arquivo.absolute.path}");
  } on FileSystemException catch (e) {
    print("❌ Não foi possível salvar o arquivo: ${e.message}");
  }

  // Prova de ida e volta: objeto -> JSON -> objeto.
  if (!catalogo.estaVazia) {
    final original = catalogo.itens.first;
    final texto = original.toJson();
    final copia = Produto.fromJson(texto);
    print("\nTeste toJson/fromJson do produto #${original.id}:");
    print("   JSON: $texto");
    print("   Objeto recriado: $copia");
  }
}
