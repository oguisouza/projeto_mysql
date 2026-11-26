import 'package:mysql_client/mysql_client.dart';

import 'database.dart';
import 'models.dart';

/// CLASSE BASE DOS DAOs (HERANÇA).
///
/// Reúne o código que qualquer DAO precisa: abrir/fechar conexão, ler listas
/// ID + descrição e validar parâmetros. O [EstoqueDao] herda tudo daqui com
/// `extends BaseDao`; um futuro ClienteDao ou VendaDao reaproveitaria o mesmo
/// código sem copiar nada.
///
/// É abstrata: não faz sentido criar um "BaseDao" sozinho.
abstract class BaseDao {
  /// Abre uma conexão, executa [acao] e SEMPRE fecha a conexão no final,
  /// mesmo se der erro (o erro é repassado para quem chamou).
  Future<T> comConexao<T>(Future<T> Function(MySQLConnection conn) acao) async {
    final conn = await Database.abrirConexao();
    try {
      return await acao(conn);
    } finally {
      await fechar(conn);
    }
  }

  Future<void> fechar(MySQLConnection? conn) async {
    if (conn != null && conn.connected) await conn.close();
  }

  /// Lê uma lista ID + descrição (usada nos menus de escolha).
  Future<List<OpcaoCadastro>> listarOpcoes(
    String sql,
    String colunaId,
    String colunaDescricao,
  ) async {
    final lista = <OpcaoCadastro>[];
    try {
      await comConexao((conn) async {
        final res = await conn.execute(sql);
        for (final row in res.rows) {
          final id = int.tryParse(row.colByName(colunaId) ?? "");
          if (id != null) {
            lista.add(OpcaoCadastro(id, row.colByName(colunaDescricao) ?? ""));
          }
        }
      });
    } catch (e) {
      print("❌ Erro ao consultar o banco: $e");
    }
    return lista;
  }

  // ---- Validações e formatação reaproveitadas pelas classes filhas ----

  String formatarData(DateTime data) => data.toIso8601String().split('T')[0];

  int validarIdPositivo(int id, String campo) {
    if (id <= 0) throw ValidacaoException("$campo inválido.");
    return id;
  }

  int validarQuantidadePositiva(int quantidade) {
    if (quantidade <= 0) {
      throw const ValidacaoException("A quantidade deve ser maior que zero.");
    }
    return quantidade;
  }

  /// Aceita só os motivos padronizados de [permitidos].
  String validarMotivo(String motivo, List<String> permitidos) {
    final texto = motivo.trim();
    if (!permitidos.contains(texto)) {
      throw ValidacaoException(
        "Motivo inválido: \"$texto\". Use: ${permitidos.join(', ')}.",
      );
    }
    return texto;
  }
}
