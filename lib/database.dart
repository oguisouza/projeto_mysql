import 'dart:io';

import 'package:mysql_client/mysql_client.dart';

class Database {
  // Classe utilitária: não deve ser instanciada.
  Database._();

  // ---- Valores padrão (privados) ----
  static const String _hostPadrao = "localhost";
  static const int _portaPadrao = 3306;
  static const String _usuarioPadrao = "root";
  static const String _senhaPadrao = "sua_senha";
  static const String _nomeBancoPadrao = "valoto_saude";

  // ---- Configuração efetiva (variáveis de ambiente têm prioridade) ----
  static String get _host => _ambiente("VALOTO_DB_HOST") ?? _hostPadrao;

  static int get _porta {
    final texto = _ambiente("VALOTO_DB_PORT");
    if (texto == null) return _portaPadrao;

    final porta = int.tryParse(texto);
    if (porta == null || porta < 1 || porta > 65535) {
      throw StateError("VALOTO_DB_PORT inválida: $texto");
    }
    return porta;
  }

  static String get _usuario => _ambiente("VALOTO_DB_USER") ?? _usuarioPadrao;

  static String get _senha => _ambiente("VALOTO_DB_PASSWORD") ?? _senhaPadrao;

  static String get _nomeBanco =>
      _ambiente("VALOTO_DB_NAME") ?? _nomeBancoPadrao;

  static String? _ambiente(String chave) {
    final valor = Platform.environment[chave]?.trim();
    return (valor == null || valor.isEmpty) ? null : valor;
  }

  static Future<MySQLConnection> abrirConexao() async {
    final conn = await MySQLConnection.createConnection(
      host: _host,
      port: _porta,
      userName: _usuario,
      password: _senha,
      databaseName: _nomeBanco,
    );

    await conn.connect();
    return conn;
  }

  /// Confere a conexão ao iniciar o programa.
  static Future<bool> testarConexao() async {
    try {
      final conn = await abrirConexao();
      await conn.close();
      return true;
    } catch (e) {
      print("❌ Não foi possível conectar ao MySQL: $e");
      return false;
    }
  }

  /// Executa [acao] dentro de uma transação: ou grava tudo, ou nada.
  /// Se [acao] lançar qualquer erro, as alterações são desfeitas (ROLLBACK)
  /// e o erro é repassado para quem chamou.
  static Future<T> emTransacao<T>(
    MySQLConnection conn,
    Future<T> Function() acao,
  ) async {
    await conn.execute("START TRANSACTION;");
    try {
      final resultado = await acao();
      await conn.execute("COMMIT;");
      return resultado;
    } catch (_) {
      try {
        await conn.execute("ROLLBACK;");
      } catch (_) {
        // Se nem o ROLLBACK funcionar, a conexão caiu e o MySQL já descarta
        // a transação aberta. Mantemos o erro original.
      }
      rethrow;
    }
  }
}
