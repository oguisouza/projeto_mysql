import 'dart:convert';

/// Exceção lançada quando um dado não passa nas regras de validação.
class ValidacaoException implements Exception {
  final String mensagem;
  const ValidacaoException(this.mensagem);

  @override
  String toString() => 'ValidacaoException: $mensagem';
}

// -----------------------------------------------------------------------------
// Funções auxiliares privadas (visíveis apenas dentro deste arquivo)
// -----------------------------------------------------------------------------

/// Arredonda para 2 casas decimais 
double _arredondar(double valor) => (valor * 100).round() / 100;

/// Garante que um ID seja um inteiro positivo.
int _validarId(int valor, String campo) {
  if (valor <= 0) {
    throw ValidacaoException('$campo deve ser maior que zero.');
  }
  return valor;
}

/// Remove a parte de horas, mantendo só a data (em UTC para evitar problemas
/// de horário de verão ao calcular diferenças em dias).
DateTime _soData(DateTime data) => DateTime.utc(data.year, data.month, data.day);

String _formatarData(DateTime data) => data.toIso8601String().split('T')[0];

// ---- Conversões usadas pelos fromMap (o banco devolve tudo como texto) ----
int? _lerInt(dynamic valor) =>
    valor == null ? null : (valor is int ? valor : int.tryParse('$valor'));

int _exigirInt(dynamic valor, String campo) =>
    _lerInt(valor) ?? (throw ValidacaoException('Campo "$campo" inválido.'));

double _exigirDouble(dynamic valor, String campo) {
  if (valor is num) return valor.toDouble();
  final numero = double.tryParse('${valor ?? ''}');
  if (numero == null) throw ValidacaoException('Campo "$campo" inválido.');
  return numero;
}

bool _lerBool(dynamic valor) =>
    valor == true || valor == 1 || '$valor' == '1' || '$valor' == 'true';

DateTime _exigirData(dynamic valor, String campo) {
  if (valor is DateTime) return valor;
  final data = DateTime.tryParse('${valor ?? ''}');
  if (data == null) throw ValidacaoException('Campo "$campo" inválido.');
  return data;
}

// =============================================================================
// INTERFACE E CLASSE BASE (reutilização de código)
// =============================================================================

/// INTERFACE: contrato de "sei me converter em Map".
/// Quem implementa é OBRIGADO a escrever o próprio toMap().
abstract interface class Mapeavel {
  Map<String, dynamic> toMap();
}

/// CLASSE BASE (HERANÇA): tudo que é comum às entidades do banco.
/// Produto e Lote herdam daqui e ganham o toJson() pronto, sem repetir código.
abstract class Entidade implements Mapeavel {
  /// ID da entidade no banco (null enquanto ainda não foi gravada).
  int? get id;

  bool get estaSalva => id != null;

  /// Converte para JSON usando o toMap() de cada classe filha (polimorfismo).
  String toJson() => jsonEncode(toMap());
}

// =============================================================================
// PRODUTO
// =============================================================================
class Produto extends Entidade {
  static const List<String> tiposPermitidos = [
    'medicamento',
    'suplemento',
    'insumo',
    'aparelho',
  ];
  static const int tamanhoMaximoNome = 150;

  // ---- Atributos privados ----
  int? _idProduto;
  int _idCategoria;
  int _idFornecedor;
  String _nome;
  String _tipo;
  /// Se o produto só pode ser vendido com receita (não precisa de validação).
  bool exigeReceita;
  double _precoCusto;
  double _precoVenda;

  /// O construtor valida todos os campos; se algum for inválido, lança
  /// [ValidacaoException] e o objeto não é criado.
  Produto({
    int? idProduto,
    required int idCategoria,
    required int idFornecedor,
    required String nome,
    required String tipo,
    required this.exigeReceita,
    required double precoCusto,
    required double precoVenda,
  }) : _idProduto = idProduto == null
           ? null
           : _validarId(idProduto, 'O ID do produto'),
       _idCategoria = _validarId(idCategoria, 'O ID da categoria'),
       _idFornecedor = _validarId(idFornecedor, 'O ID do fornecedor'),
       _nome = _validarNome(nome),
       _tipo = _validarTipo(tipo),
       _precoCusto = _validarPreco(precoCusto, 'O preço de custo', permitirZero: true),
       _precoVenda = _validarPreco(precoVenda, 'O preço de venda') {
    validarConsistencia();
  }

  /// Cria um Produto a partir de um Map (linha do banco ou JSON lido).
  /// Passa pelo construtor, então as mesmas validações valem aqui.
  factory Produto.fromMap(Map<String, dynamic> map) => Produto(
    idProduto: _lerInt(map['id_produto']),
    idCategoria: _exigirInt(map['id_categoria'], 'id_categoria'),
    idFornecedor: _exigirInt(map['id_fornecedor'], 'id_fornecedor'),
    nome: '${map['nome'] ?? ''}',
    tipo: '${map['tipo'] ?? ''}',
    exigeReceita: _lerBool(map['exige_receita']),
    precoCusto: _exigirDouble(map['preco_custo'], 'preco_custo'),
    precoVenda: _exigirDouble(map['preco_venda'], 'preco_venda'),
  );

  factory Produto.fromJson(String json) =>
      Produto.fromMap(jsonDecode(json) as Map<String, dynamic>);

  @override
  int? get id => _idProduto;

  /// As chaves são os mesmos nomes das colunas da tabela `produtos`.
  @override
  Map<String, dynamic> toMap() => {
    'id_produto': _idProduto,
    'id_categoria': _idCategoria,
    'id_fornecedor': _idFornecedor,
    'nome': _nome,
    'tipo': _tipo,
    'exige_receita': exigeReceita,
    'preco_custo': _precoCusto,
    'preco_venda': _precoVenda,
    'margem_percentual': margemPercentual, // calculado (ignorado no fromMap)
  };

  // ---- Validações (privadas e estáticas, reaproveitadas pelo construtor e setters) ----
  static String _validarNome(String valor) {
    final nome = valor.trim();
    if (nome.isEmpty) {
      throw const ValidacaoException('O nome do produto não pode ser vazio.');
    }
    if (nome.length > tamanhoMaximoNome) {
      throw ValidacaoException(
        'O nome do produto pode ter no máximo $tamanhoMaximoNome caracteres.',
      );
    }
    return nome;
  }

  static String _validarTipo(String valor) {
    final tipo = valor.trim().toLowerCase();
    if (!tiposPermitidos.contains(tipo)) {
      throw ValidacaoException(
        'Tipo inválido "$valor". Use: ${tiposPermitidos.join(' / ')}.',
      );
    }
    return tipo;
  }

  static double _validarPreco(
    double valor,
    String campo, {
    bool permitirZero = false,
  }) {
    if (valor.isNaN || valor.isInfinite) {
      throw ValidacaoException('$campo é um valor numérico inválido.');
    }
    if (valor < 0 || (!permitirZero && valor == 0)) {
      throw ValidacaoException(
        permitirZero
            ? '$campo não pode ser negativo.'
            : '$campo deve ser maior que zero.',
      );
    }
    return _arredondar(valor);
  }

  static int _validarQuantidade(int quantidade) {
    if (quantidade < 0) {
      throw const ValidacaoException('A quantidade não pode ser negativa.');
    }
    return quantidade;
  }

  /// Regra que envolve mais de um campo: venda não pode ser menor que o custo.
  /// Chamada pelo construtor e pelo DAO antes de gravar no banco (assim a
  /// edição campo a campo não fica travada pela ordem em que os valores mudam).
  void validarConsistencia() {
    if (_precoVenda < _precoCusto) {
      throw ValidacaoException(
        'O preço de venda (R\$ ${_precoVenda.toStringAsFixed(2)}) não pode ser '
        'menor que o preço de custo (R\$ ${_precoCusto.toStringAsFixed(2)}).',
      );
    }
  }

  // ---- Getters e setters ----
  int? get idProduto => _idProduto;
  set idProduto(int? valor) =>
      _idProduto = valor == null ? null : _validarId(valor, 'O ID do produto');

  int get idCategoria => _idCategoria;
  set idCategoria(int valor) =>
      _idCategoria = _validarId(valor, 'O ID da categoria');

  int get idFornecedor => _idFornecedor;
  set idFornecedor(int valor) =>
      _idFornecedor = _validarId(valor, 'O ID do fornecedor');

  String get nome => _nome;
  set nome(String valor) => _nome = _validarNome(valor);

  String get tipo => _tipo;
  set tipo(String valor) => _tipo = _validarTipo(valor);


  double get precoCusto => _precoCusto;
  set precoCusto(double valor) =>
      _precoCusto = _validarPreco(valor, 'O preço de custo', permitirZero: true);

  double get precoVenda => _precoVenda;
  set precoVenda(double valor) =>
      _precoVenda = _validarPreco(valor, 'O preço de venda');

  // ---- Métodos de cálculo ----

  /// Lucro por unidade vendida (venda - custo).
  double get lucroUnitario => _arredondar(_precoVenda - _precoCusto);

  /// Margem de lucro sobre o preço de VENDA, em %.
  double get margemPercentual =>
      _precoVenda == 0 ? 0 : _arredondar(lucroUnitario / _precoVenda * 100);

  /// Markup: acréscimo sobre o preço de CUSTO, em %.
  double get markupPercentual =>
      _precoCusto == 0 ? 0 : _arredondar(lucroUnitario / _precoCusto * 100);

  /// Quanto custa comprar [quantidade] unidades.
  double calcularCustoTotal(int quantidade) =>
      _arredondar(_precoCusto * _validarQuantidade(quantidade));

  /// Quanto se arrecada vendendo [quantidade] unidades.
  double calcularReceitaTotal(int quantidade) =>
      _arredondar(_precoVenda * _validarQuantidade(quantidade));

  /// Lucro ao vender [quantidade] unidades.
  double calcularLucroTotal(int quantidade) =>
      _arredondar(lucroUnitario * _validarQuantidade(quantidade));

  /// Preço de venda após um desconto de [percentual] (0 a 100).
  /// Não altera o produto, apenas devolve o valor calculado.
  double calcularPrecoComDesconto(double percentual) {
    if (percentual.isNaN || percentual < 0 || percentual > 100) {
      throw const ValidacaoException('O desconto deve estar entre 0 e 100%.');
    }
    return _arredondar(_precoVenda * (1 - percentual / 100));
  }

  @override
  String toString() {
    return "[$idProduto] $nome | Tipo: $tipo | Receita: ${exigeReceita ? 'Sim' : 'Não'} | Preço Venda: R\$ ${precoVenda.toStringAsFixed(2)} | Margem: ${margemPercentual.toStringAsFixed(1)}%";
  }
}

// =============================================================================
// LOTE
// =============================================================================
class Lote extends Entidade {
  static const int tamanhoMaximoNumeroLote = 50;

  // ---- Atributos privados ----
  int? _idLote;
  int _idProduto;
  String _numeroLote;
  DateTime _dataFabricacao;
  DateTime _dataValidade;
  int _quantidadeAtual;

  Lote({
    int? idLote,
    required int idProduto,
    required String numeroLote,
    required DateTime dataFabricacao,
    required DateTime dataValidade,
    required int quantidadeAtual,
  }) : _idLote = idLote == null ? null : _validarId(idLote, 'O ID do lote'),
       _idProduto = _validarId(idProduto, 'O ID do produto'),
       _numeroLote = _validarNumeroLote(numeroLote),
       _dataFabricacao = _validarDataFabricacao(dataFabricacao),
       _dataValidade = _soData(dataValidade),
       _quantidadeAtual = _validarQuantidade(quantidadeAtual) {
    _validarPeriodo(_dataFabricacao, _dataValidade);
  }

  factory Lote.fromMap(Map<String, dynamic> map) => Lote(
    idLote: _lerInt(map['id_lote']),
    idProduto: _exigirInt(map['id_produto'], 'id_produto'),
    numeroLote: '${map['numero_lote'] ?? ''}',
    dataFabricacao: _exigirData(map['data_fabricacao'], 'data_fabricacao'),
    dataValidade: _exigirData(map['data_validade'], 'data_validade'),
    quantidadeAtual: _exigirInt(map['quantidade_atual'], 'quantidade_atual'),
  );

  factory Lote.fromJson(String json) =>
      Lote.fromMap(jsonDecode(json) as Map<String, dynamic>);

  @override
  int? get id => _idLote;

  /// Datas em texto AAAA-MM-DD, porque JSON não tem tipo de data.
  @override
  Map<String, dynamic> toMap() => {
    'id_lote': _idLote,
    'id_produto': _idProduto,
    'numero_lote': _numeroLote,
    'data_fabricacao': _formatarData(_dataFabricacao),
    'data_validade': _formatarData(_dataValidade),
    'quantidade_atual': _quantidadeAtual,
    'status_validade': statusValidade, // calculado (ignorado no fromMap)
  };

  // ---- Validações ----
  static String _validarNumeroLote(String valor) {
    final numero = valor.trim();
    if (numero.isEmpty) {
      throw const ValidacaoException('O número do lote não pode ser vazio.');
    }
    if (numero.length > tamanhoMaximoNumeroLote) {
      throw ValidacaoException(
        'O número do lote pode ter no máximo $tamanhoMaximoNumeroLote caracteres.',
      );
    }
    return numero;
  }

  static DateTime _validarDataFabricacao(DateTime valor) {
    final data = _soData(valor);
    if (data.isAfter(_soData(DateTime.now()))) {
      throw const ValidacaoException(
        'A data de fabricação não pode estar no futuro.',
      );
    }
    return data;
  }

  static void _validarPeriodo(DateTime fabricacao, DateTime validade) {
    if (!validade.isAfter(fabricacao)) {
      throw const ValidacaoException(
        'A data de validade deve ser posterior à data de fabricação.',
      );
    }
  }

  static int _validarQuantidade(int valor) {
    if (valor < 0) {
      throw const ValidacaoException('A quantidade não pode ser negativa.');
    }
    return valor;
  }

  static int _validarQuantidadePositiva(int valor) {
    if (valor <= 0) {
      throw const ValidacaoException('A quantidade deve ser maior que zero.');
    }
    return valor;
  }

  // ---- Getters e setters ----
  int? get idLote => _idLote;
  set idLote(int? valor) =>
      _idLote = valor == null ? null : _validarId(valor, 'O ID do lote');

  int get idProduto => _idProduto;
  set idProduto(int valor) => _idProduto = _validarId(valor, 'O ID do produto');

  String get numeroLote => _numeroLote;
  set numeroLote(String valor) => _numeroLote = _validarNumeroLote(valor);

  DateTime get dataFabricacao => _dataFabricacao;
  set dataFabricacao(DateTime valor) {
    final nova = _validarDataFabricacao(valor);
    _validarPeriodo(nova, _dataValidade);
    _dataFabricacao = nova;
  }

  DateTime get dataValidade => _dataValidade;
  set dataValidade(DateTime valor) {
    final nova = _soData(valor);
    _validarPeriodo(_dataFabricacao, nova);
    _dataValidade = nova;
  }

  int get quantidadeAtual => _quantidadeAtual;
  set quantidadeAtual(int valor) => _quantidadeAtual = _validarQuantidade(valor);

  // ---- Movimentação de estoque (regra interna do lote) ----

  /// Soma [quantidade] unidades ao lote.
  void adicionarEstoque(int quantidade) {
    _quantidadeAtual += _validarQuantidadePositiva(quantidade);
  }

  /// Retira [quantidade] unidades do lote; falha se não houver saldo.
  void retirarEstoque(int quantidade) {
    _validarQuantidadePositiva(quantidade);
    if (quantidade > _quantidadeAtual) {
      throw ValidacaoException(
        'Estoque insuficiente! Disponível: $_quantidadeAtual, Solicitado: $quantidade',
      );
    }
    _quantidadeAtual -= quantidade;
  }

  bool get temEstoque => _quantidadeAtual > 0;

  // ---- Métodos de cálculo (validade) ----

  /// Dias entre [hoje] (padrão: data atual) e [validade]. Negativo = vencido.
  static int calcularDiasParaVencer(DateTime validade, {DateTime? hoje}) {
    return _soData(validade).difference(_soData(hoje ?? DateTime.now())).inDays;
  }

  /// Texto amigável para o prazo restante.
  static String descreverStatusValidade(
    int diasParaVencer, {
    int diasAlerta = 30,
  }) {
    if (diasParaVencer < 0) return 'VENCIDO há ${-diasParaVencer} dia(s)';
    if (diasParaVencer == 0) return 'VENCE HOJE';
    if (diasParaVencer <= diasAlerta) return 'VENCE EM $diasParaVencer dia(s)';
    return 'VÁLIDO';
  }

  int get diasParaVencer => calcularDiasParaVencer(_dataValidade);

  bool get estaVencido => diasParaVencer < 0;

  /// Verdadeiro se ainda não venceu, mas vence em até [dias] dias.
  bool venceEmBreve({int dias = 30}) =>
      !estaVencido && diasParaVencer <= dias;

  /// Duração total da validade (fabricação até vencimento), em dias.
  int get prazoTotalEmDias => _dataValidade.difference(_dataFabricacao).inDays;

  /// Quanto da vida útil ainda resta, de 0 a 100%.
  double get percentualVidaUtilRestante {
    final total = prazoTotalEmDias;
    final dias = diasParaVencer;
    final restante = dias < 0 ? 0 : (dias > total ? total : dias);
    return _arredondar(restante / total * 100);
  }

  String get statusValidade => descreverStatusValidade(diasParaVencer);

  /// Valor imobilizado no lote, dado o preço de custo unitário do produto.
  double calcularValorEmEstoque(double precoCusto) {
    if (precoCusto.isNaN || precoCusto < 0) {
      throw const ValidacaoException('O preço de custo é inválido.');
    }
    return _arredondar(precoCusto * _quantidadeAtual);
  }

  @override
  String toString() {
    return "Lote #$idLote | N°: $numeroLote | Prod ID: $idProduto | Qtd: $quantidadeAtual | Val: ${_formatarData(dataValidade)} ($statusValidade)";
  }
}

// =============================================================================
// OPÇÃO DE CADASTRO (categorias, fornecedores, clientes, funcionários...)
// =============================================================================
/// Par ID + descrição lido do banco, usado para montar as listas do menu.
class OpcaoCadastro implements Mapeavel {
  final int id;
  final String descricao;

  const OpcaoCadastro(this.id, this.descricao);

  @override
  Map<String, dynamic> toMap() => {'id': id, 'descricao': descricao};

  @override
  String toString() => "$id - $descricao";
}

// =============================================================================
// MOTIVOS DE MOVIMENTAÇÃO
// =============================================================================
/// Motivos padronizados. São os mesmos textos que já existem no banco e que o
/// Power BI usa (as medidas de perdas procuram "venc", "danific" e "avaria").
class MotivosMovimentacao {
  MotivosMovimentacao._();

  static const String compra = 'Compra';
  static const String reposicao = 'Reposição';
  static const String venda = 'Venda';
  static const String vencimento = 'Vencimento';
  static const String danificado = 'Danificado';
  static const String ajusteInventario = 'Ajuste de inventário';

  /// Motivos aceitos numa entrada de lote.
  static const List<String> entrada = [compra, reposicao];

  /// Saídas que NÃO são venda (perdas e ajustes). A venda tem fluxo próprio,
  /// que também grava em `vendas` e `itens_venda`.
  static const List<String> saidaAvulsa = [
    vencimento,
    danificado,
    ajusteInventario,
  ];
}

// =============================================================================
// ITEM DE PEDIDO (carrinho de uma venda)
// =============================================================================
class ItemPedido implements Mapeavel {
  final Produto produto;
  int _quantidade;

  ItemPedido(this.produto, int quantidade)
    : _quantidade = Lote._validarQuantidadePositiva(quantidade) {
    if (produto.idProduto == null) {
      throw const ValidacaoException('O produto do item precisa ter ID.');
    }
  }

  int get idProduto => produto.idProduto!;

  int get quantidade => _quantidade;

  /// Soma mais unidades do mesmo produto ao item.
  void somar(int quantidade) {
    _quantidade += Lote._validarQuantidadePositiva(quantidade);
  }

  /// Subtotal estimado pelo preço de venda atual do produto.
  double get subtotal => _arredondar(produto.precoVenda * _quantidade);

  @override
  Map<String, dynamic> toMap() => {
    'id_produto': idProduto,
    'produto': produto.nome,
    'quantidade': _quantidade,
    'subtotal': subtotal,
  };
}

// =============================================================================
// RESUMO DE VENDA (o que foi gravado no banco)
// =============================================================================
class ResumoVenda implements Mapeavel {
  final int idVenda;
  final double total;
  final List<String> linhas;

  const ResumoVenda(this.idVenda, this.total, this.linhas);

  @override
  Map<String, dynamic> toMap() => {
    'id_venda': idVenda,
    'total': total,
    'itens': linhas,
  };
}

// =============================================================================
// COLEÇÕES DE OBJETOS
// =============================================================================

/// Coleção GENÉRICA de entidades: guarda uma lista de objetos e oferece
/// buscar, filtrar, remover e converter tudo para Map/JSON.
/// Funciona para qualquer classe que herde de [Entidade].
class Colecao<T extends Entidade> implements Mapeavel {
  final List<T> _itens = [];

  Colecao([Iterable<T>? itens]) {
    if (itens != null) adicionarTodos(itens);
  }

  /// Cópia somente leitura: ninguém de fora altera a lista sem passar aqui.
  List<T> get itens => List.unmodifiable(_itens);
  int get quantidade => _itens.length;
  bool get estaVazia => _itens.isEmpty;

  /// Adiciona um item, impedindo dois objetos com o mesmo ID.
  void adicionar(T item) {
    final id = item.id;
    if (id != null && buscarPorId(id) != null) {
      throw ValidacaoException('Já existe um item com o ID $id na coleção.');
    }
    _itens.add(item);
  }

  void adicionarTodos(Iterable<T> itens) {
    for (final item in itens) {
      adicionar(item);
    }
  }

  T? buscarPorId(int id) {
    for (final item in _itens) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// Devolve true se algum item foi removido.
  bool removerPorId(int id) {
    final antes = _itens.length;
    _itens.removeWhere((item) => item.id == id);
    return _itens.length < antes;
  }

  List<T> filtrar(bool Function(T item) teste) => _itens.where(teste).toList();

  /// Lista de objetos -> lista de Maps (cada item usa o próprio toMap).
  @override
  Map<String, dynamic> toMap() => {
    'quantidade': quantidade,
    'itens': [for (final item in _itens) item.toMap()],
  };

  String toJson() => const JsonEncoder.withIndent('  ').convert(toMap());
}

/// Catálogo = coleção de produtos + consultas que só fazem sentido para produto.
class Catalogo extends Colecao<Produto> {
  Catalogo([super.itens]);

  List<Produto> get exigemReceita => filtrar((p) => p.exigeReceita);

  List<Produto> doTipo(String tipo) => filtrar((p) => p.tipo == tipo);

  /// Quantos produtos existem de cada tipo. Ex: {medicamento: 3, insumo: 5}
  Map<String, int> contarPorTipo() {
    final contagem = <String, int>{};
    for (final p in _itens) {
      contagem.update(p.tipo, (total) => total + 1, ifAbsent: () => 1);
    }
    return contagem;
  }

  double get margemMedia => estaVazia
      ? 0
      : _arredondar(
          _itens.fold(0.0, (soma, p) => soma + p.margemPercentual) / quantidade,
        );

  /// Produtos do maior para o menor lucro por unidade.
  List<Produto> ordenadosPorLucro() =>
      [..._itens]..sort((a, b) => b.lucroUnitario.compareTo(a.lucroUnitario));

  /// Sobrescreve o toMap da classe mãe e acrescenta um resumo.
  @override
  Map<String, dynamic> toMap() => {
    ...super.toMap(),
    'margem_media_percentual': margemMedia,
    'por_tipo': contarPorTipo(),
  };
}

/// Coleção de lotes + consultas de validade e saldo.
class EstoqueLotes extends Colecao<Lote> {
  EstoqueLotes([super.itens]);

  int get totalUnidades => _itens.fold(0, (soma, l) => soma + l.quantidadeAtual);

  List<Lote> get vencidos => filtrar((l) => l.estaVencido);

  List<Lote> vencendoEmBreve({int dias = 30}) =>
      filtrar((l) => l.venceEmBreve(dias: dias));

  List<Lote> doProduto(int idProduto) =>
      filtrar((l) => l.idProduto == idProduto);

  @override
  Map<String, dynamic> toMap() => {
    ...super.toMap(),
    'total_unidades': totalUnidades,
    'lotes_vencidos': vencidos.length,
  };
}
