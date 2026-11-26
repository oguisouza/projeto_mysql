import 'package:mysql_client/mysql_client.dart';

import 'base_dao.dart';
import 'database.dart';
import 'models.dart';

/// DAO do estoque. Herda de [BaseDao] a conexão, as validações e a leitura
/// de listas, e só implementa o que é específico de produtos, lotes e vendas.
class EstoqueDao extends BaseDao {
  // ---------------------------------------------------------------------------
  // LISTAS PARA OS MENUS (sempre lidas do banco, nunca fixas no código)
  // ---------------------------------------------------------------------------
  Future<List<OpcaoCadastro>> listarCategorias() => listarOpcoes(
    "SELECT id_categoria, nome FROM categorias ORDER BY id_categoria;",
    "id_categoria",
    "nome",
  );

  Future<List<OpcaoCadastro>> listarFornecedores() => listarOpcoes(
    "SELECT id_fornecedor, razao_social FROM fornecedores ORDER BY id_fornecedor;",
    "id_fornecedor",
    "razao_social",
  );

  Future<List<OpcaoCadastro>> listarClientes() => listarOpcoes(
    "SELECT id_cliente, nome FROM clientes ORDER BY id_cliente;",
    "id_cliente",
    "nome",
  );

  Future<List<OpcaoCadastro>> listarFuncionarios() => listarOpcoes(
    "SELECT id_funcionario, CONCAT(nome, ' (', cargo, ')') AS descricao "
        "FROM funcionarios ORDER BY id_funcionario;",
    "id_funcionario",
    "descricao",
  );

  // ---------------------------------------------------------------------------
  // 1. CADASTRAR NOVO PRODUTO
  // ---------------------------------------------------------------------------
  Future<void> cadastrarProduto(Produto produto) async {
    MySQLConnection? conn;
    try {
      produto.validarConsistencia();

      conn = await Database.abrirConexao();
      var sql = """
        INSERT INTO produtos (id_categoria, id_fornecedor, nome, tipo, exige_receita, preco_custo, preco_venda)
        VALUES (:cat, :forn, :nome, :tipo, :receita, :custo, :venda);
      """;
      await conn.execute(sql, {
        "cat": produto.idCategoria,
        "forn": produto.idFornecedor,
        "nome": produto.nome,
        "tipo": produto.tipo,
        "receita": produto.exigeReceita ? 1 : 0,
        "custo": produto.precoCusto,
        "venda": produto.precoVenda,
      });
      print("✅ Produto registrado com sucesso na VALOTO SAÚDE!");
    } on ValidacaoException catch (e) {
      print("❌ Dados inválidos: ${e.mensagem}");
    } catch (e) {
      print("❌ Erro ao cadastrar produto: $e");
    } finally {
      await fechar(conn);
    }
  }

  // ---------------------------------------------------------------------------
  // 2. LISTAR TODOS OS PRODUTOS
  // ---------------------------------------------------------------------------
  Future<List<Produto>> buscarProdutos() async {
    List<Produto> lista = [];
    MySQLConnection? conn;
    try {
      conn = await Database.abrirConexao();
      var result = await conn.execute(
        "SELECT * FROM produtos ORDER BY id_produto;",
      );
      for (var row in result.rows) {
        try {
          lista.add(Produto.fromMap(row.assoc()));
        } on ValidacaoException catch (e) {
          // Um registro fora das regras não derruba a listagem inteira.
          print("⚠️ Produto ignorado (dados inválidos no banco): ${e.mensagem}");
        }
      }
    } catch (e) {
      print("❌ Erro ao buscar produtos: $e");
    } finally {
      await fechar(conn);
    }
    return lista;
  }

  /// Todos os produtos dentro de uma coleção [Catalogo].
  Future<Catalogo> buscarCatalogo() async => Catalogo(await buscarProdutos());

  /// Todos os lotes como objetos [Lote], dentro de uma coleção [EstoqueLotes].
  Future<EstoqueLotes> buscarLotes() async {
    final lotes = EstoqueLotes();
    try {
      await comConexao((conn) async {
        final res = await conn.execute(
          "SELECT id_lote, id_produto, numero_lote, data_fabricacao, "
          "data_validade, quantidade_atual FROM lotes "
          "ORDER BY data_validade, id_lote;",
        );
        for (final row in res.rows) {
          try {
            lotes.adicionar(Lote.fromMap(row.assoc()));
          } on ValidacaoException catch (e) {
            print("⚠️ Lote ignorado (dados inválidos no banco): ${e.mensagem}");
          }
        }
      });
    } catch (e) {
      print("❌ Erro ao buscar lotes: $e");
    }
    return lotes;
  }

  // ---------------------------------------------------------------------------
  // 3. REGISTRAR ENTRADA DE LOTE (lote + movimentação na mesma transação)
  // ---------------------------------------------------------------------------
  Future<void> registrarEntrada(Lote lote, String motivo) async {
    MySQLConnection? conn;
    try {
      validarQuantidadePositiva(lote.quantidadeAtual);
      final motivoValido = validarMotivo(motivo, MotivosMovimentacao.entrada);

      conn = await Database.abrirConexao();
      final c = conn;

      final idLoteGerado = await Database.emTransacao(c, () async {
        final prod = await c.execute(
          "SELECT id_produto FROM produtos WHERE id_produto = :id;",
          {"id": lote.idProduto},
        );
        if (prod.rows.isEmpty) {
          throw ValidacaoException("Produto #${lote.idProduto} não encontrado.");
        }

        final resLote = await c.execute(
          """
          INSERT INTO lotes (id_produto, numero_lote, data_fabricacao, data_validade, quantidade_atual)
          VALUES (:idProd, :numLote, :dtFab, :dtVal, :qtd);
          """,
          {
            "idProd": lote.idProduto,
            "numLote": lote.numeroLote,
            "dtFab": formatarData(lote.dataFabricacao),
            "dtVal": formatarData(lote.dataValidade),
            "qtd": lote.quantidadeAtual,
          },
        );
        final idLote = resLote.lastInsertID.toInt();

        await c.execute(
          """
          INSERT INTO movimentacoes_estoque
            (id_lote, tipo_movimentacao, quantidade, data_movimentacao, motivo)
          VALUES (:lote, 'entrada', :qtd, NOW(), :motivo);
          """,
          {
            "lote": idLote,
            "qtd": lote.quantidadeAtual,
            "motivo": motivoValido,
          },
        );
        return idLote;
      });

      print("✅ Entrada de estoque do Lote #$idLoteGerado confirmada!");
    } on ValidacaoException catch (e) {
      print("❌ Dados inválidos: ${e.mensagem}");
    } catch (e) {
      print("❌ Erro ao registrar entrada de lote (nada foi gravado): $e");
    } finally {
      await fechar(conn);
    }
  }

  // ---------------------------------------------------------------------------
  // 4. REGISTRAR VENDA
  //    Grava vendas + itens_venda + baixa nos lotes + movimentações "Venda",
  //    tudo numa transação só. Os lotes são escolhidos por FEFO (o que vence
  //    primeiro sai primeiro) e lotes vencidos nunca são vendidos.
  // ---------------------------------------------------------------------------

  /// Unidades disponíveis para venda (lotes com saldo e dentro da validade).
  Future<int> estoqueDisponivel(int idProduto) async {
    MySQLConnection? conn;
    try {
      conn = await Database.abrirConexao();
      final res = await conn.execute(
        """
        SELECT COALESCE(SUM(quantidade_atual), 0) AS total
        FROM lotes
        WHERE id_produto = :id AND quantidade_atual > 0 AND data_validade > CURDATE();
        """,
        {"id": idProduto},
      );
      return int.tryParse(res.rows.first.colByName("total") ?? "") ?? 0;
    } catch (e) {
      print("❌ Erro ao consultar estoque: $e");
      return 0;
    } finally {
      await fechar(conn);
    }
  }

  Future<ResumoVenda?> registrarVenda({
    int? idCliente,
    required int idFuncionario,
    required List<ItemPedido> itens,
  }) async {
    MySQLConnection? conn;
    try {
      validarIdPositivo(idFuncionario, "ID do funcionário");
      if (idCliente != null) validarIdPositivo(idCliente, "ID do cliente");
      if (itens.isEmpty) {
        throw const ValidacaoException("A venda precisa de pelo menos um item.");
      }

      conn = await Database.abrirConexao();
      final c = conn;

      final resumo = await Database.emTransacao(c, () async {
        // Cabeçalho da venda (cliente é opcional no banco).
        final resVenda = idCliente == null
            ? await c.execute(
                "INSERT INTO vendas (id_cliente, id_funcionario, data_venda) "
                "VALUES (NULL, :func, NOW());",
                {"func": idFuncionario},
              )
            : await c.execute(
                "INSERT INTO vendas (id_cliente, id_funcionario, data_venda) "
                "VALUES (:cli, :func, NOW());",
                {"cli": idCliente, "func": idFuncionario},
              );
        final idVenda = resVenda.lastInsertID.toInt();

        var total = 0.0;
        final linhas = <String>[];

        for (final item in itens) {
          // Preço sempre lido do banco no momento da venda.
          final resProd = await c.execute(
            "SELECT nome, preco_venda FROM produtos WHERE id_produto = :id;",
            {"id": item.idProduto},
          );
          if (resProd.rows.isEmpty) {
            throw ValidacaoException("Produto #${item.idProduto} não encontrado.");
          }
          final nome = resProd.rows.first.colByName("nome") ?? "";
          final preco = double.parse(
            resProd.rows.first.colByName("preco_venda") ?? "0",
          );

          // FOR UPDATE trava os lotes até o COMMIT: duas vendas ao mesmo
          // tempo não conseguem vender a mesma unidade.
          final resLotes = await c.execute(
            """
            SELECT id_lote, quantidade_atual
            FROM lotes
            WHERE id_produto = :id AND quantidade_atual > 0 AND data_validade > CURDATE()
            ORDER BY data_validade, id_lote
            FOR UPDATE;
            """,
            {"id": item.idProduto},
          );
          final lotes = [
            for (final r in resLotes.rows)
              (
                id: int.parse(r.colByName("id_lote")!),
                saldo: int.parse(r.colByName("quantidade_atual")!),
              ),
          ];

          final disponivel = lotes.fold<int>(0, (soma, l) => soma + l.saldo);
          if (disponivel < item.quantidade) {
            throw ValidacaoException(
              "Estoque dentro da validade insuficiente para $nome: "
              "disponível $disponivel, pedido ${item.quantidade}.",
            );
          }

          var faltam = item.quantidade;
          for (final lote in lotes) {
            if (faltam == 0) break;
            final retirar = faltam < lote.saldo ? faltam : lote.saldo;

            await c.execute(
              "UPDATE lotes SET quantidade_atual = quantidade_atual - :qtd "
              "WHERE id_lote = :lote;",
              {"qtd": retirar, "lote": lote.id},
            );
            await c.execute(
              "INSERT INTO itens_venda (id_venda, id_lote, quantidade, preco_unitario) "
              "VALUES (:venda, :lote, :qtd, :preco);",
              {"venda": idVenda, "lote": lote.id, "qtd": retirar, "preco": preco},
            );
            await c.execute(
              """
              INSERT INTO movimentacoes_estoque
                (id_lote, tipo_movimentacao, quantidade, data_movimentacao, motivo, id_funcionario)
              VALUES (:lote, 'saida', :qtd, NOW(), :motivo, :func);
              """,
              {
                "lote": lote.id,
                "qtd": retirar,
                "motivo": MotivosMovimentacao.venda,
                "func": idFuncionario,
              },
            );
            faltam -= retirar;
          }

          final subtotal = preco * item.quantidade;
          total += subtotal;
          linhas.add(
            "${item.quantidade} x $nome  (R\$ ${preco.toStringAsFixed(2)})  "
            "= R\$ ${subtotal.toStringAsFixed(2)}",
          );
        }

        return ResumoVenda(idVenda, total, linhas);
      });

      print("✅ Venda #${resumo.idVenda} registrada com sucesso!");
      return resumo;
    } on ValidacaoException catch (e) {
      print("❌ Venda não registrada: ${e.mensagem}");
      return null;
    } catch (e) {
      print("❌ Erro ao registrar venda (nada foi gravado): $e");
      return null;
    } finally {
      await fechar(conn);
    }
  }

  // ---------------------------------------------------------------------------
  // 5. REGISTRAR SAÍDA POR PERDA OU AJUSTE (venda tem fluxo próprio)
  // ---------------------------------------------------------------------------
  Future<void> registrarSaida(int idLote, int quantidade, String motivo) async {
    MySQLConnection? conn;
    try {
      validarIdPositivo(idLote, "ID do lote");
      validarQuantidadePositiva(quantidade);
      final motivoValido = validarMotivo(
        motivo,
        MotivosMovimentacao.saidaAvulsa,
      );

      conn = await Database.abrirConexao();
      final c = conn;

      await Database.emTransacao(c, () async {
        // FOR UPDATE: ninguém mexe no saldo deste lote até o COMMIT.
        final res = await c.execute(
          "SELECT quantidade_atual FROM lotes WHERE id_lote = :id FOR UPDATE;",
          {"id": idLote},
        );
        if (res.rows.isEmpty) {
          throw ValidacaoException("Lote #$idLote não encontrado.");
        }

        final qtdAtual = int.parse(
          res.rows.first.colByName("quantidade_atual") ?? "0",
        );
        if (quantidade > qtdAtual) {
          throw ValidacaoException(
            "Estoque insuficiente! Disponível: $qtdAtual, Solicitado: $quantidade",
          );
        }

        await c.execute(
          "UPDATE lotes SET quantidade_atual = quantidade_atual - :qtd WHERE id_lote = :id;",
          {"qtd": quantidade, "id": idLote},
        );
        await c.execute(
          """
          INSERT INTO movimentacoes_estoque
            (id_lote, tipo_movimentacao, quantidade, data_movimentacao, motivo)
          VALUES (:lote, 'saida', :qtd, NOW(), :motivo);
          """,
          {
            "lote": idLote,
            "qtd": quantidade,
            "motivo": motivoValido,
          },
        );
      });

      print(
        "✅ Saída de $quantidade unidade(s) do Lote #$idLote registrada "
        "($motivoValido).",
      );
    } on ValidacaoException catch (e) {
      print("❌ ${e.mensagem}");
    } catch (e) {
      print("❌ Erro ao registrar saída (nada foi gravado): $e");
    } finally {
      await fechar(conn);
    }
  }

  // ---------------------------------------------------------------------------
  // 6. CONSULTAR RELATÓRIO DE LOTES DISPONÍVEIS
  // ---------------------------------------------------------------------------
  Future<void> relatorioLotes() async {
    MySQLConnection? conn;
    try {
      conn = await Database.abrirConexao();
      var sql = """
        SELECT l.id_lote, p.nome AS produto, l.numero_lote, l.quantidade_atual, l.data_validade
        FROM lotes l
        JOIN produtos p ON l.id_produto = p.id_produto
        ORDER BY l.data_validade ASC;
      """;
      var res = await conn.execute(sql);

      print(
        "\n================ RELATÓRIO DE ESTOQUE DE LOTES (VALOTO SAÚDE) ================",
      );
      for (var row in res.rows) {
        // Cálculo do prazo de validade feito pela própria classe Lote.
        final validade = DateTime.tryParse(
          row.colByName("data_validade").toString(),
        );
        final status = validade == null
            ? "sem data"
            : Lote.descreverStatusValidade(
                Lote.calcularDiasParaVencer(validade),
              );

        print(
          "Lote ID: ${row.colByName("id_lote")} | Produto: ${row.colByName("produto")} | N°: ${row.colByName("numero_lote")} | Qtd: ${row.colByName("quantidade_atual")} | Validade: ${row.colByName("data_validade")} | Status: $status",
        );
      }
      print(
        "=================================================================================\n",
      );
    } catch (e) {
      print("❌ Erro ao obter relatório: $e");
    } finally {
      await fechar(conn);
    }
  }

  // ---------------------------------------------------------------------------
  // 7. BUSCAR PRODUTO POR ID
  // ---------------------------------------------------------------------------
  Future<Produto?> buscarProdutoPorId(int id) async {
    MySQLConnection? conn;
    try {
      validarIdPositivo(id, "ID do produto");

      conn = await Database.abrirConexao();
      var res = await conn.execute(
        "SELECT * FROM produtos WHERE id_produto = :id;",
        {"id": id},
      );
      if (res.rows.isEmpty) return null;

      return Produto.fromMap(res.rows.first.assoc());
    } on ValidacaoException catch (e) {
      print("❌ ${e.mensagem}");
      return null;
    } catch (e) {
      print("❌ Erro ao buscar produto: $e");
      return null;
    } finally {
      await fechar(conn);
    }
  }

  // ---------------------------------------------------------------------------
  // 8. ATUALIZAR PRODUTO
  // ---------------------------------------------------------------------------
  Future<void> atualizarProduto(Produto produto) async {
    MySQLConnection? conn;
    try {
      final idProduto = produto.idProduto;
      if (idProduto == null) {
        throw const ValidacaoException(
          "O produto não possui ID; não é possível atualizar.",
        );
      }
      produto.validarConsistencia();

      conn = await Database.abrirConexao();
      var sql = """
        UPDATE produtos
        SET id_categoria = :cat, id_fornecedor = :forn, nome = :nome,
            tipo = :tipo, exige_receita = :receita,
            preco_custo = :custo, preco_venda = :venda
        WHERE id_produto = :id;
      """;
      var res = await conn.execute(sql, {
        "cat": produto.idCategoria,
        "forn": produto.idFornecedor,
        "nome": produto.nome,
        "tipo": produto.tipo,
        "receita": produto.exigeReceita ? 1 : 0,
        "custo": produto.precoCusto,
        "venda": produto.precoVenda,
        "id": idProduto,
      });

      if (res.affectedRows.toInt() > 0) {
        print("✅ Produto #$idProduto atualizado com sucesso!");
      } else {
        print(
          "⚠️ Nenhuma alteração feita (dados iguais ou produto não existe).",
        );
      }
    } on ValidacaoException catch (e) {
      print("❌ Dados inválidos: ${e.mensagem}");
    } catch (e) {
      print("❌ Erro ao atualizar produto: $e");
    } finally {
      await fechar(conn);
    }
  }

  // ---------------------------------------------------------------------------
  // 9. DELETAR PRODUTO
  // ---------------------------------------------------------------------------
  Future<void> deletarProduto(int idProduto) async {
    MySQLConnection? conn;
    try {
      validarIdPositivo(idProduto, "ID do produto");

      conn = await Database.abrirConexao();

      // Impede apagar produto que já tem lotes (preserva o histórico de estoque)
      var check = await conn.execute(
        "SELECT COUNT(*) AS total FROM lotes WHERE id_produto = :id;",
        {"id": idProduto},
      );
      int totalLotes = int.parse(
        check.rows.first.colByName("total").toString(),
      );
      if (totalLotes > 0) {
        print(
          "❌ Não é possível deletar: o produto possui $totalLotes lote(s) cadastrado(s).",
        );
        return;
      }

      var res = await conn.execute(
        "DELETE FROM produtos WHERE id_produto = :id;",
        {"id": idProduto},
      );

      if (res.affectedRows.toInt() > 0) {
        print("✅ Produto #$idProduto deletado com sucesso!");
      } else {
        print("❌ Produto não encontrado.");
      }
    } on ValidacaoException catch (e) {
      print("❌ ${e.mensagem}");
    } catch (e) {
      print("❌ Erro ao deletar produto: $e");
    } finally {
      await fechar(conn);
    }
  }
}
