# Valoto Saúde – Gestão de Insumos de Diabetes

Aplicação de terminal em Dart que controla produtos, lotes, vendas e
movimentações de estoque no banco MySQL `valoto_saude`.

## Conteúdo do repositório

| Pasta | O que tem |
|---|---|
| `bin/`, `lib/` | Código da aplicação em Dart |
| `banco/` | `valoto_saude.sql` (cria o banco, as 9 tabelas e carrega os dados) e `modelo_valoto_saude.mwb` (modelo do MySQL Workbench) |
| `powerbi/` | `dashboard_valoto.pbix` (dashboard no Power BI Desktop) e o link do dashboard publicado no Power BI Service |
| `documentacao/` | Diagrama de fluxo de dados e templates das telas do dashboard |

## Como rodar

1. Crie o banco executando `banco/valoto_saude.sql` no MySQL (Workbench ou linha de comando).
2. Ajuste a senha do MySQL em `lib/database.dart` ou na variável `VALOTO_DB_PASSWORD`.
3. Rode o programa:

```powershell
dart pub get
dart run
```

O programa conecta direto no MySQL com as configurações de `lib/database.dart`
e abre o menu. Na venda, é informado o vendedor responsável.

### Configuração por variáveis de ambiente (opcional)

| Variável             | Padrão         |
|----------------------|----------------|
| `VALOTO_DB_HOST`     | `localhost`    |
| `VALOTO_DB_PORT`     | `3306`         |
| `VALOTO_DB_USER`     | `root`         |
| `VALOTO_DB_PASSWORD` | *(senha definida em `database.dart`)* |
| `VALOTO_DB_NAME`     | `valoto_saude` |

Exemplo (PowerShell, só na janela atual):

```powershell
$env:VALOTO_DB_PASSWORD = "outra_senha"
dart run
```

## Regras principais

- **Venda (opção 4)** grava `vendas`, `itens_venda`, dá baixa nos lotes e
  registra a movimentação "Venda", tudo numa única transação. Os lotes saem por
  FEFO (vence primeiro, sai primeiro) e lotes vencidos nunca são vendidos.
  Produtos que exigem receita pedem confirmação, e a venda registra o vendedor.
- **Saída avulsa (opção 5)** é só para perdas e ajustes: Vencimento,
  Danificado ou Ajuste de inventário.
- **Entrada (opção 3)** aceita os motivos Compra ou Reposição.
- Categorias, fornecedores, clientes e funcionários são sempre listados a partir
  do banco.
- Enter vazio num campo obrigatório cancela a operação sem gravar nada. Valores
  inválidos (datas, números) fazem a pergunta ser repetida.
- Datas aceitam `DD/MM/AAAA` ou `AAAA-MM-DD`.

- Opção **9** exporta catálogo e lotes para `exportacao_valoto.json`; opção **0** sai.


## Entrega 13 (POO Avançada)

Onde cada item pedido na atividade aparece no código:

| Pedido | Onde está |
|---|---|
| **Interface** | `Mapeavel` (lib/models.dart): contrato `toMap()`, implementado por Produto, Lote, OpcaoCadastro, ItemPedido, ResumoVenda e pelas coleções |
| **Herança (entidades)** | `Entidade` (classe abstrata) → `Produto` e `Lote` herdam `id`, `estaSalva` e `toJson()` |
| **Herança (acesso ao banco)** | `BaseDao` (lib/base_dao.dart) → `EstoqueDao extends BaseDao` reaproveita conexão, validações e listas |
| **Coleções de objetos** | `Colecao<T extends Entidade>` (genérica: adicionar, buscarPorId, removerPorId, filtrar) → `Catalogo` e `EstoqueLotes` herdam e somam consultas próprias (por tipo, margem média, vencidos, total de unidades) |
| **toMap / toJson** | `toMap()`, `toJson()`, `fromMap()` e `fromJson()` em Produto e Lote; menu **opção 9** exporta tudo para `exportacao_valoto.json` e testa objeto → JSON → objeto |
| **Refatoração** | Leitura do banco agora usa `Produto.fromMap(row.assoc())` em vez de conversão manual; helpers repetidos foram para `BaseDao`; método `comConexao()` abre e fecha a conexão automaticamente |

Estrutura: `bin/main.dart` e `lib/` (base_dao, console, database, estoque_dao, models).
