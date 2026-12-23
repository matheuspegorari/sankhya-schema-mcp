# Sankhya Schema MCP

[![release](https://img.shields.io/github/v/release/matheuspegorari/sankhya-schema-mcp?label=release&color=blue)](https://github.com/matheuspegorari/sankhya-schema-mcp/releases/latest)

Servidor MCP (Model Context Protocol) que conecta o Claude Code e/ou o Codex CLI ao banco do Sankhya ERP, permitindo explorar tabelas, campos, índices, relacionamentos e executar queries SQL diretamente durante uma conversa.

Três modos de acesso: `direct` conecta no banco pelo driver; `dbe` consulta pelo DB Explorer do próprio Sankhya do cliente, para quando só a porta HTTP da aplicação é alcançável; `api` consulta o mesmo DB Explorer pelo gateway oficial da Sankhya (`api.sankhya.com.br`), para quando o cliente bloqueou o login do DBE. O modo é **de cada cliente**: um mesmo servidor atende **vários clientes**, cadastrados em `clients.json`, cada um com o seu `mode` e o seu banco, e mistura os três à vontade. Sem `clients.json`, `SANKHYA_MODE` (**obrigatório**: `direct` ou `dbe`) define o modo do cliente único montado do `.env`; o modo `api` só existe via `clients.json`. Veja [Qual modo usar](#qual-modo-usar), [Escolhendo o modo e o banco](#escolhendo-o-modo-e-o-banco), [Modo DBE](#modo-dbe-sem-conexão-com-o-banco), [Modo API](#modo-api-gateway-oficial-da-sankhya) e [Vários clientes](#vários-clientes).

Suporta os **dois bancos** distribuídos pela Sankhya no ambiente de desenvolvimento:

| Banco | Driver | Imagem Docker | Porta | Endereçamento |
|-------|--------|---------------|-------|---------------|
| Oracle (padrão) | `oracledb` em modo **thick** (Instant Client 21c, compatível com Oracle 11.2+) | `sankhyaimages/skdev-oracle:1.1.0` | 1521 | SID `XE` |
| SQL Server | `pymssql` (wheel com FreeTDS embutido — não exige driver de sistema operacional) | `sankhyaimages/skdev-mssql:1.1.0` | 1433 | database `jiva` |

O banco é escolhido por `SANKHYA_DB_TYPE` (no `.env` ou, por cliente, no `clients.json`) — veja [Configuração do banco](#configuração-do-banco).

### Qual modo usar

| Modo | Como chega aos dados | Use quando | O que você precisa ter | Onde se configura |
|------|----------------------|------------|------------------------|-------------------|
| `direct` | Driver do banco (`oracledb` ou `pymssql`), direto na porta do banco | A porta do banco (1521/1433) é alcançável da sua máquina | Host, usuário e senha do banco | `.env` (`SANKHYA_DB_*`) ou `clients.json` (`db_*`) |
| `dbe` | Login no Sankhya (`MobileLoginSP.login`) e consultas pelo DB Explorer | Só a porta HTTP do Sankhya é alcançável, e o login do DBE funciona | URL, usuário e senha do Sankhya | `.env` (`SANKHYA_DBE_*`) ou `clients.json` (`dbe_*`) |
| `api` | O mesmo DB Explorer, pelo gateway oficial `api.sankhya.com.br` | O cliente bloqueou o login do DBE | `api_token` do cliente **e** AppKey, usuário e senha do gateway | **Só** `clients.json` (`api_token`), mais `SANKHYA_API_*` no `.env` |

Na dúvida, siga a ordem: `direct` se você alcança o banco; senão `dbe`; se o login do DBE for recusado, `api`. Os modos `dbe` e `api` têm os mesmos limites (só `SELECT`/`WITH`, 5000 linhas, sem `EXPLAIN PLAN`). Nos três, o SQL é o do banco por trás do cliente (`db_type`).

---

## Funcionalidades

| Tool | O que faz |
|------|-----------|
| `describe_table` | Colunas, tipos, nullable, **descrição em português** e **todos os valores aceitos** dos campos enumerados |
| `search_tables` | Busca tabelas por nome parcial (ex: `TGF`, `TSIUSU`), **com a descrição de cada uma** |
| `search_columns` | Descobre em quais tabelas existe determinado campo (ex: `CODPARC`), **com a descrição por tabela** |
| `search_entities` | Busca EntityNames (instâncias Sankhya) por nome ou descrição |
| `get_foreign_keys` | FKs do banco **e** as ligações lógicas do dicionário (as que o JAPE enxerga) |
| `get_indexes` | Mostra índices e suas colunas |
| `run_query` | Executa SELECT e retorna resultado formatado (somente leitura) |
| `list_clients` | Clientes cadastrados no `clients.json`, sem credenciais |
| `get_triggers` | Triggers de uma tabela: momento, evento e se estão ativas (no vocabulário de cada banco) |
| `validate_query` | Valida sintaxe SQL sem executar (EXPLAIN PLAN no Oracle, SHOWPLAN_ALL no SQL Server). Nos modos DBE e API não há plano: a query é executada (somente leitura) e o resultado descartado |
| `table_sample` | Amostra de dados reais, **com o rótulo ao lado do código** (`L (Liberada)`) |
| `list_modules` | Visão geral dos módulos Sankhya por prefixo de tabela |
| `check_updates` | Diz se há versão mais nova publicada e o que mudou |

### Por que `describe_table` traz os valores dos campos

O comentário de coluna do catálogo vem **vazio** na base Sankhya (0 de 69.782
colunas medidas). A semântica mora no dicionário da aplicação, e é de lá que a
tool tira a descrição (`TDDCAM`) e o domínio dos campos enumerados (`TDDOPC`):

```
| campo  | tipo        | nulo | descricao         | opcoes                                    |
| TIPMOV | VARCHAR2(1) | S    | Tipo de Movimento | P=Pedido de venda; V=Venda; C=Compra; ... |
```

Sem isso, quem escreve a query precisa adivinhar o literal do `WHERE`. Em
`TGFCAB.TIPMOV`, `V` (Venda) e `P` (Pedido de venda) são **ambos válidos** —
trocar um pelo outro devolve o documento errado sem levantar nenhum erro de
SQL. E o mesmo nome de campo tem domínio diferente em tabelas diferentes:
`TIPMOV` existe em 17 tabelas, com de 2 a 24 opções cada.

Por isso a saída não é resumida nem truncada: assertividade da resposta vem
antes de economia de tokens.

O `search_tables` e o `search_columns` bebem da mesma fonte, para a etapa de
descoberta não depender de adivinhação de nome:

```
search_tables("TGFCAB")            search_columns("CODPARC", "TGF")
| tabela    | linhas | descricao |            | tabela  | campo   | ... | descricao     |
| TGFCAB    | 95     | Entrada e Saída de …|  | TGFAAXN | CODPARC | ... | Parceiro      |
| TGFCABLIG | 0      | Auto relacionamentos …| | TGFACO | CODPARC | ... | Cód. Parceiro |
```

Tabela fora do dicionário (backup, temporária — 31% do catálogo) continua
aparecendo, apenas sem verbete.

### A lista de opções não esgota o dado gravado

O dicionário declara o que a **aplicação** oferece, não o que está **gravado**.
Na base medida, `TGFCAB.TIPMOV` tem `Z` em 23 das 139 linhas sem constar em
`TDDOPC`.

Na prática:

- **Filtro por igualdade** (`WHERE TIPMOV = 'P'`): use a lista de `opcoes`. É
  para isso que ela existe.
- **Filtro exaustivo** (`IN`, `NOT IN`) ou **agrupamento** por esse campo:
  confirme antes com `table_sample` ou um `SELECT campo, COUNT(*) … GROUP BY`.
  Montar `IN (...)` só com a lista declarada perde linha em silêncio.

Por isso o `table_sample` deixa **sem rótulo** o valor que não está no
dicionário — é assim que ele se denuncia, em vez de passar por código válido.

---

## Pré-requisitos

| Requisito | Versão mínima | Como verificar |
|-----------|---------------|----------------|
| Python | 3.10+ | `python --version` |
| Git | qualquer | `git --version` |
| Claude Code e/ou Codex CLI | qualquer | `claude --version` / `codex --version` |
| Banco | Oracle 11.2+ ou SQL Server 2017+ | Acesso via host:porta |

**Windows adicional:** PowerShell 7+ (`pwsh`) — [Instalar aqui](https://aka.ms/powershell)

**Linux adicional (somente para Oracle):**
```bash
sudo apt-get install -y curl unzip libaio1
# Ubuntu 24+: substituir libaio1 por libaio1t64
```

> **Para SQL Server**, instale o driver à parte — ele fica fora do `requirements.txt` porque quem usa só Oracle não precisa dele, e a wheel do `pymssql` não existe para toda combinação de plataforma e versão de Python:
>
> ```bash
> pip install -r requirements-sqlserver.txt
> ```
>
> Não há dependência de sistema operacional: o `pymssql` traz o FreeTDS na própria wheel, ao contrário do `pyodbc`, que exigiria o `msodbcsql`.

---

## Instalação rápida

### Windows

```powershell
git clone https://github.com/matheuspegorari/sankhya-schema-mcp.git
cd sankhya-schema-mcp
pwsh -File setup.ps1
```

### Linux

```bash
git clone https://github.com/matheuspegorari/sankhya-schema-mcp.git
cd sankhya-schema-mcp
bash setup.sh
```

O script de setup executa automaticamente:
1. Menu de seleção dos CLIs onde registrar o MCP (Claude Code, Codex CLI ou ambos — default: Claude Code)
2. Download e extração do Oracle Instant Client 21c (do GitHub Releases — necessário só para Oracle)
3. Criação do ambiente virtual Python (`.venv/`)
4. Instalação das dependências (`mcp`, `oracledb`, `python-dotenv`)
5. Registro do servidor MCP nos CLIs escolhidos (Claude Code: `~/.claude.json` / Codex: `~/.codex/config.toml`)

Para pular o menu (automação), use a flag de CLI:

```powershell
# Windows
pwsh -File setup.ps1 -Cli both     # claude | codex | both
```

```bash
# Linux
bash setup.sh --cli both           # claude | codex | both
```

Após o setup, configure o `.env` (cliente único; **`SANKHYA_MODE` é obrigatório**: `direct` ou `dbe`) **ou** o `clients.json` (um ou vários clientes, cada um com o seu `mode`: `direct`, `dbe` ou `api`). Para usar o modo `api`, o `clients.json` é o único caminho e as três variáveis `SANKHYA_API_*` entram no `.env`. Reinicie o CLI escolhido. Sem `SANKHYA_MODE` (e sem `clients.json`) o MCP não sobe e diz o que falta.

Veja **[INSTALACAO.md](INSTALACAO.md)** para o guia completo passo a passo, configuração de credenciais e solução de problemas.

---

## Configuração do banco

Copie o arquivo de exemplo e edite com suas credenciais:

```bash
cp .env.example .env
```

### Escolhendo o modo e o banco

Este trecho vale para o cliente único montado do `.env`, que só pode ser `direct` ou `dbe`. Com `clients.json`, o modo e a conexão são de cada cliente (veja [Vários clientes](#vários-clientes)) e o `.env` não é lido para isso, com uma exceção: a credencial do gateway do [modo `api`](#modo-api-gateway-oficial-da-sankhya) (`SANKHYA_API_*`) sempre mora no `.env`. Três chaves definem o destino:

| Chave | Valores | Default | Para que serve |
|-------|---------|---------|----------------|
| `SANKHYA_MODE` | `direct` \| `dbe` | **nenhum, obrigatório sem `clients.json`** | Como o MCP chega ao banco: `direct` conecta pelo driver; `dbe` consulta pelo DB Explorer do Sankhya (veja [Modo DBE](#modo-dbe-sem-conexão-com-o-banco)) |
| `SANKHYA_DB_TYPE` | `oracle` \| `sqlserver` | `oracle` | Escolhe o dialeto, o driver e as queries de catálogo. Vale nos dois modos |
| `SANKHYA_DB_DATABASE` | nome do database | `jiva` | Só no SQL Server, que endereça database em vez de SID/service name |

`SANKHYA_MODE` não tem padrão: sem ele (e sem `clients.json`) o servidor falha na subida e diz o que falta. Um padrão tentaria conectar no banco justamente onde só o DB Explorer é alcançável, e o erro viria como "conexão recusada". **Instalações antigas precisam acrescentar `SANKHYA_MODE=direct` ao `.env`.**
O default de `SANKHYA_DB_TYPE` é `oracle`. Valor desconhecido em qualquer das duas chaves faz o servidor falhar na subida, em vez de conectar no banco errado.

**Oracle** (`.env`):
```ini
SANKHYA_MODE=direct
SANKHYA_DB_TYPE=oracle
SANKHYA_DB_HOST=localhost
SANKHYA_DB_PORT=1521
# Conexão por SID (padrão). Para conectar por service name, use SANKHYA_DB_SERVICE_NAME (tem precedência).
SANKHYA_DB_SERVICE=XE
# SANKHYA_DB_SERVICE_NAME=ORCLPDB1
SANKHYA_DB_USER=SANKHYA
SANKHYA_DB_PASSWORD=developer
```

**SQL Server** (`.env`):
```ini
SANKHYA_MODE=direct
SANKHYA_DB_TYPE=sqlserver
SANKHYA_DB_HOST=localhost
SANKHYA_DB_PORT=1433
SANKHYA_DB_DATABASE=jiva
SANKHYA_DB_USER=SANKHYA
SANKHYA_DB_PASSWORD=developer
```

> O arquivo `.env` está no `.gitignore` e nunca será versionado.

### Modo DBE: sem conexão com o banco

Quando só a porta HTTP do Sankhya é alcançável (a do Oracle ou do SQL Server está fechada), o MCP pode trabalhar pelo **DB Explorer** da própria aplicação. No modo `dbe` ele não abre conexão com o banco: faz login com usuário e senha do Sankhya (`MobileLoginSP.login`), guarda o `jsessionid` durante a vida do processo e manda **toda** consulta para `DbExplorerSP.executeQuery`.

| Chave | Obrigatória no modo `dbe` | Para que serve |
|-------|---------------------------|----------------|
| `SANKHYA_MODE` | sim (`dbe`) | Liga o modo. Sem padrão. Com `clients.json`, o modo é a chave `mode` de cada cliente |
| `SANKHYA_DBE_URL` | sim | Endereço do Sankhya (`http://host:8380`). `/mge` no fim é aceito e ignorado |
| `SANKHYA_DBE_USER` | sim | Usuário do Sankhya (não é o usuário do banco) |
| `SANKHYA_DBE_PASSWORD` | sim | Senha do usuário |
| `SANKHYA_DB_TYPE` | não, mas confira | O banco por trás. O SQL é escrito para ele: `oracle` (padrão) ou `sqlserver` |

```ini
SANKHYA_MODE=dbe
SANKHYA_DBE_URL=http://sankhya.exemplo.com.br:8380
SANKHYA_DBE_USER=usuario_sankhya
SANKHYA_DBE_PASSWORD=senha_sankhya
SANKHYA_DB_TYPE=oracle
```

Falta de qualquer variável derruba o servidor na subida, com a lista do que falta. A sessão é aberta na primeira consulta e refeita sozinha se a aplicação a recusar (expirou, reiniciou); ao encerrar o servidor ele tenta fazer o logout.

O DB Explorer **não é um terminal SQL**, e isso muda o comportamento de algumas tools:

- Só aceita `SELECT` e `WITH`. A escrita é recusada pela própria aplicação, além da allowlist deste servidor.
- Não tem bind: os parâmetros são escritos no texto como literal, com escape de aspas.
- Devolve no máximo **5000 linhas** por consulta. As tools que precisam do resultado inteiro (colunas, índices, FKs, triggers) falham com mensagem clara em vez de entregar parte como se fosse tudo; `search_tables` e `search_columns` avisam que as descrições ficaram incompletas; `list_modules` conta no banco em vez de listar nomes (o catálogo passa de 5000 tabelas).
- Não há `EXPLAIN PLAN`. `validate_query` **executa** a consulta (somente leitura) e descarta o resultado, e diz isso na resposta.
- Datas chegam como texto e são convertidas de volta para data.

O SQL continua adaptado ao banco: o catálogo (`ALL_TABLES` no Oracle, `INFORMATION_SCHEMA`/`sys.*` no SQL Server) e as triggers (`ALL_TRIGGERS` × `sys.triggers`) usam a query de cada dialeto.

> O usuário do Sankhya enxerga o que o perfil dele permite no DB Explorer. Use um usuário com acesso somente a esse recurso, e trate o `.env` como credencial de aplicação.

### Modo API: gateway oficial da Sankhya

Alguns clientes bloqueiam o `MobileLoginSP.login` no Sankhya deles, e com isso o [modo DBE](#modo-dbe-sem-conexão-com-o-banco) deixa de funcionar. O modo `api` faz a mesma coisa (consulta o DB Explorer, sem conexão com o banco), mas autentica pelo gateway oficial `api.sankhya.com.br`, que roteia para o Sankhya do cliente pelo token dele:

1. `POST https://api.sankhya.com.br/login` com `AppKey`, `Token`, `Username` e `Password` devolve um bearer;
2. cada consulta vai ao gateway (`gateway/v1/mge/service.sbr`) com `Authorization: Bearer`.

**Há duas camadas de credencial, em dois lugares:**

| Credencial | Onde fica | O que identifica |
|------------|-----------|------------------|
| `api_token` | `clients.json`, **em cada cliente** `api` | O cliente: decide qual Sankhya responde |
| `SANKHYA_API_APPKEY`, `SANKHYA_API_USER`, `SANKHYA_API_PASSWORD` | `.env` (ou `.sankhya-mcp.env`), **uma vez** | Quem integra pelo gateway: a mesma credencial vale para todos os clientes `api` |

**Este repositório não traz nenhuma dessas credenciais.** A AppKey, o usuário e a senha do gateway são emitidos pela Sankhya para o integrador (na Vidya, é a credencial da Vidya: peça ao responsável); consulte a documentação do gateway em [developer.sankhya.com.br](https://developer.sankhya.com.br). O `api_token` é do cliente: peça-o a quem administra o Sankhya dele. Sem esse conjunto, use `dbe` ou `direct`.

`.env`:
```ini
SANKHYA_API_APPKEY=appkey_do_integrador
SANKHYA_API_APPKEY_SANDBOX=appkey_do_sandbox   # só se houver cliente com "sandbox": true
SANKHYA_API_USER=usuario_do_gateway
SANKHYA_API_PASSWORD=senha_do_gateway
```

`clients.json`:
```json
{
  "gama": {"descricao": "Gama SA (gateway oficial)", "mode": "api", "db_type": "oracle",
           "db_schema": "SANKHYA", "api_token": "token_do_cliente_no_gateway"}
}
```

Como se comporta:

- `db_type` diz qual banco está por trás (o SQL é escrito para ele): `oracle` (padrão) ou `sqlserver`.
- O login é feito na **primeira consulta** do cliente. A credencial do `.env` só é conferida nesse momento, então o servidor sobe mesmo sem ela quando há clientes `direct` ou `dbe` no mesmo arquivo; se faltar, a consulta do cliente `api` falha dizendo quais variáveis definir.
- `"sandbox": true` no cliente aponta para `api.sandbox.sankhya.com.br` em vez de `api.sankhya.com.br`. Sem a chave (ou `null`/`false`) vale a produção. Só tem efeito no modo `api`. O `api_token` precisa ser o do sandbox, e o login usa a AppKey do sandbox (`SANKHYA_API_APPKEY_SANDBOX` no `.env`, sem fallback para a de produção); usuário e senha são os mesmos.
- Há uma sessão por `api_token` e ambiente. O bearer vale 12 h: se o gateway responder HTTP 401, ou HTTP 403 com o código `GTW3403` (bearer vencido ou inválido), o login é refeito uma vez. Erro HTTP mostra o corpo da resposta, com token, AppKey, senha e bearer mascarados.
- Ao encerrar o servidor, cada sessão aberta faz logout (`MobileLoginSP.logout`, melhor esforço). Se o processo for morto à força (`SIGKILL`, ou `SIGTERM` sem tratamento), o logout não roda e a sessão expira sozinha após 30 minutos de inatividade.
- Mesmos limites do DBE: só `SELECT`/`WITH`, 5000 linhas por consulta, sem bind (parâmetros viram literal) e sem `EXPLAIN PLAN`.
- `SANKHYA_MODE=api` no `.env` **não existe**: o token é por cliente, então o modo só funciona via `clients.json`.
- O tráfego vai por HTTPS ao gateway. O `api_token` e a senha do gateway ficam em texto puro no `clients.json` e no `.env`: ambos estão no `.gitignore`, e o `clients.json` deve ter `chmod 600`.

### Vários clientes

Um mesmo MCP pode atender vários clientes, cada um com o seu modo e o seu banco. O cadastro é o arquivo **`clients.json`** na raiz do projeto. Use `clients.example.json` como modelo:

```json
{
  "acme": {"descricao": "Acme Ltda", "mode": "dbe", "default": true, "db_type": "oracle",
           "dbe_url": "http://sankhya.acme.com.br:8380",
           "dbe_user": "usuario_sankhya", "dbe_password": "senha_sankhya"},
  "beta": {"descricao": "Beta SA", "mode": "direct", "db_type": "sqlserver", "db_schema": "SANKHYA",
           "db_host": "10.0.0.9", "db_database": "jiva",
           "db_user": "usuario_banco", "db_password": "senha_banco"},
  "gama": {"descricao": "Gama SA", "mode": "api", "db_type": "oracle",
           "api_token": "token_do_cliente_no_gateway"}
}
```

**O modo é de cada cliente.** A chave `mode` (`direct`, `dbe` ou `api`) é obrigatória em toda entrada e decide qual conjunto de credenciais dela é usado: `db_*` no `direct`, `dbe_*` no `dbe`, `api_token` no `api`. Um mesmo arquivo mistura os três modos. Só o conjunto do modo da entrada é exigido; o outro pode ficar de fora (ou guardado, para quando você trocar o modo daquele cliente). É por isso que, no `clients.example.json`, `acme` e `beta` trazem os conjuntos `db_*` e `dbe_*` juntos: o conjunto que não é do `mode` da entrada é ignorado. Cliente sem `mode`, ou sem as credenciais do seu modo, derruba a subida, em vez de sumir da lista em silêncio.

| Chave | Obrigatória | Para que serve |
|-------|-------------|----------------|
| `mode` | sempre | `direct` (conecta no banco pelo driver), `dbe` (consulta pelo DB Explorer do Sankhya do cliente) ou `api` (o mesmo DB Explorer, pelo gateway oficial `api.sankhya.com.br`; use quando o cliente bloqueou o login do DBE). Veja [Qual modo usar](#qual-modo-usar) |
| `db_host`, `db_user`, `db_password` | se `mode` é `direct` | Banco do cliente. Não há `localhost` implícito aqui: esquecer o host apontaria para a máquina local |
| `db_port`, `db_service`, `db_service_name`, `db_database` | não | Como no `.env` (porta segue o banco: 1521 ou 1433) |
| `dbe_url`, `dbe_user`, `dbe_password` | se `mode` é `dbe` | Sankhya do cliente e credencial da aplicação |
| `sandbox` | não (só `api`) | `true` usa o gateway de sandbox (`api.sandbox.sankhya.com.br`); `null`/ausente/`false`, a produção |
| `api_token` | se `mode` é `api` | Token do cliente no gateway. A credencial do gateway (AppKey, usuário e senha) **não** vai aqui: é uma só para todos os clientes `api` e mora no `.env` (`SANKHYA_API_APPKEY`, `SANKHYA_API_USER`, `SANKHYA_API_PASSWORD`). Detalhes em [Modo API](#modo-api-gateway-oficial-da-sankhya) |
| `db_type` | não (`oracle`) | O banco do cliente: `oracle` ou `sqlserver`. Pode diferir entre clientes |
| `db_schema` | não | Schema das tabelas, como `SANKHYA_DB_SCHEMA` |
| `descricao` | não | Texto mostrado em `list_clients` |
| `default` | não | `true` marca o cliente usado quando a chamada não informa `client`. **No máximo um**; dois derrubam a subida |

As chaves seguem o nome da variável do `.env` sem o `SANKHYA_` (`db_type` ↔ `SANKHYA_DB_TYPE`). Chave desconhecida (`pasword`, `db_hots`) é erro, não é ignorada. O nome do cliente não distingue maiúsculas de minúsculas. Cada cliente `direct` Oracle tem o seu pool de conexões.

**Como o cliente é escolhido.** Toda tool de banco recebe o parâmetro `client`; `list_clients` mostra os cadastrados, sem credenciais.
- `client` informado: vale esse cliente.
- `client` omitido: vale o `default`. Sem `default` e com mais de um cliente, a tool **recusa** e lista os clientes, sem executar nada.
- Com mais de um cliente cadastrado, toda resposta começa com `Cliente: acme · Oracle · DBE`, para você conferir qual banco respondeu.

O MCP não pergunta nada sozinho: quem decide é o Claude, a partir do que você disse. As instruções do servidor mandam perguntar quando o cliente não está claro, em vez de adivinhar. Para não ser perguntado toda vez, marque um `default` ou diga o cliente padrão do projeto no `CLAUDE.md`.

**Onde fica o arquivo.** Ordem de busca: `SANKHYA_CLIENTS_FILE` (que precisa existir), depois `clients.json` na raiz do MCP. Para um cadastro por projeto, ponha `SANKHYA_CLIENTS_FILE=/caminho/clients.json` no `.sankhya-mcp.env` do projeto. Sem arquivo, as variáveis `SANKHYA_*` do `.env` valem como um único cliente chamado `default`. Com o arquivo, o `.env` não entra para modo nem conexão (`SANKHYA_MODE`, `SANKHYA_DB_HOST`, `SANKHYA_DBE_URL` etc.): tudo vem de cada cliente. A única exceção é a credencial do gateway do modo `api` (`SANKHYA_API_APPKEY`, `SANKHYA_API_USER`, `SANKHYA_API_PASSWORD`), que continua vindo do ambiente (`.env` ou `.sankhya-mcp.env`).

**Credenciais.** O arquivo guarda as senhas em texto puro e está no `.gitignore`: use `chmod 600 clients.json` (o servidor avisa se outros usuários da máquina podem lê-lo). O cadastro é feito só editando o arquivo. Não há tool para cadastrar cliente de propósito: a senha passaria pela conversa e ficaria no histórico.

### Configuração por projeto (override)

O `.env` acima é a configuração **geral** (usada por padrão em qualquer projeto). Para apontar o MCP a um banco diferente em um projeto específico, crie um arquivo **`.sankhya-mcp.env`** na raiz desse projeto (o diretório onde você abre o Claude Code).

Na inicialização, o MCP carrega primeiro o `.env` geral e, em seguida, o `.sankhya-mcp.env` do projeto — as variáveis do projeto **sobrescrevem** as do geral. Inclua apenas o que difere; o restante é herdado.

Isso vale também para o **tipo de banco**: dá para manter o `.env` geral no Oracle e apontar um projeto específico para o SQL Server — ou o contrário — sem mexer na configuração dos outros.

Exemplo de `.sankhya-mcp.env` em um projeto que conecta por service name:
```ini
SANKHYA_DB_HOST=10.100.56.7
SANKHYA_DB_SERVICE_NAME=MEUBANCO.EXEMPLO.COM.BR
SANKHYA_DB_USER=USUARIO_PROJETO
SANKHYA_DB_PASSWORD=senha_do_projeto
```

Exemplo de um projeto que roda contra o SQL Server, herdando o resto do `.env` geral:
```ini
SANKHYA_DB_TYPE=sqlserver
SANKHYA_DB_PORT=1433
SANKHYA_DB_DATABASE=jiva
```

> **Atenção:** o `.sankhya-mcp.env` contém credenciais. Adicione-o ao `.gitignore` do projeto.

---

## Verificação

**Claude Code** — reinicie e execute:

```
/mcp
```

O servidor `sankhya-schema` deve aparecer com status **connected**.

**Codex CLI** — reinicie e execute no terminal:

```bash
codex mcp list
```

O servidor `sankhya-schema` deve aparecer na lista. Na primeira chamada de tool, aprove quando solicitado (ou ajuste a `approval_policy` no `~/.codex/config.toml`).

---

## Exemplos de uso no chat

```
Descreva a tabela TGFCAB

Quais tabelas do Sankhya têm o campo CODPARC?

Mostre os índices de TGFDIN

Valide esta query:
SELECT CAB.NUNOTA, CAB.CODPARC, DIN.DTVENC
FROM TGFCAB CAB
JOIN TGFDIN DIN ON DIN.NUNOTA = CAB.NUNOTA
WHERE CAB.CODTIPOPER = 1

Liste os módulos disponíveis no schema

Busque a entidade "Parceiro"
```

---

## Segurança

- Apenas `SELECT` é permitido — comandos DML/DDL (INSERT, UPDATE, DELETE, DROP etc.) são bloqueados por uma allowlist textual na aplicação
- A validação é textual e não cobre tudo: uma função que já existe no schema com `PRAGMA AUTONOMOUS_TRANSACTION`, chamada em `SELECT pacote.funcao(x) FROM DUAL`, grava mesmo assim
- A conexão é local — nenhum dado sai da máquina. No modo DBE a consulta sai por HTTP até o Sankhya configurado em `SANKHYA_DBE_URL`: prefira `https` fora da rede interna, porque usuário e senha viajam no login. No modo API ela sai por HTTPS até `api.sankhya.com.br`, com o `api_token` do cliente e a credencial do gateway
- Credenciais ficam no `.env` local, fora do controle de versão
- `SELECT ... INTO` é rejeitado pela allowlist. No Oracle não é sintaxe válida em SQL puro; no SQL Server **criaria tabela** — escrita disfarçada de leitura, e lá não existe `READ ONLY` de sessão para recusá-la
- Como o usuário recomendado é somente-leitura e normalmente **não** é o dono das tabelas, defina `SANKHYA_DB_SCHEMA` com o schema onde elas moram (ver abaixo) — sem isso, parte das tools responde "objeto não existe"

---

## Schema das tabelas (`SANKHYA_DB_SCHEMA`)

Nome de tabela sem qualificação é resolvido no schema do usuário conectado — vale para os dois bancos. Quando o login do MCP não é o dono das tabelas, o caso normal ao seguir a recomendação de usar um usuário somente-leitura, três tools param de funcionar:

| Tool | Sintoma |
|---|---|
| `table_sample` | `ORA-00942` no Oracle, `Invalid object name` no SQL Server |
| `search_entities` | falha ao ler `TDDINS` |
| `describe_table` | funciona, mas **perde** a tradução de EntityName, a descrição em português dos campos e os valores dos campos enumerados — sem exibir erro |
| `get_foreign_keys` | funciona, mas **perde** as ligações lógicas do dicionário; as FKs do banco continuam |
| `get_indexes` | funciona, mas **perde** a tradução de EntityName |

> ⚠️ Sem o dicionário acessível, `describe_table` deixa de mostrar os domínios
> (`TIPMOV = P-Pedido de venda; V-Venda; …`) e quem escreve a query volta a ter
> que adivinhar o literal do `WHERE`. Configurar `SANKHYA_DB_SCHEMA` não é
> cosmético.

As demais tools leem as views de catálogo (`ALL_TAB_COLUMNS`/`INFORMATION_SCHEMA.COLUMNS`, `ALL_TABLES`/`INFORMATION_SCHEMA.TABLES`, …), que listam tudo que o usuário consegue ver independente do schema corrente, e não são afetadas.

A correção é informar o schema:

```ini
# .env (pasta do MCP) — padrão de todos os projetos
SANKHYA_DB_SCHEMA=SANKHYA
```

Com a variável definida, o MCP qualifica as quatro referências não qualificadas que existem — a amostra do `table_sample` e as três consultas ao `TDDINS` — passando a escrever `SANKHYA.TGFCAB` e `SANKHYA.TDDINS`. Ausente, os nomes saem crus e o comportamento é o anterior.

No **Oracle**, além disso, cada conexão recebe um `ALTER SESSION SET CURRENT_SCHEMA`. Isso não é necessário para as queries acima, que já vão qualificadas — serve ao `run_query`, cujo SQL é escrito por quem chama: com a sessão apontada, `FROM TGFCAB` funciona sem qualificar à mão.

No **SQL Server não há equivalente de sessão**: o schema padrão vem do mapeamento do login (`ALTER USER ... WITH DEFAULT_SCHEMA`), é persistente e exige privilégio, então não é papel deste servidor mexer nisso. Lá vale só o qualificador — e no `run_query` o nome precisa ser qualificado à mão (`FROM SANKHYA.TGFCAB`).

Para um projeto que precisa de outro schema, sobrescreva apenas ali com o `.sankhya-mcp.env` (ver `INSTALACAO.md`):

```ini
# .sankhya-mcp.env na raiz do projeto
SANKHYA_DB_SCHEMA=TESTE
```

Para uma consulta pontual em outro schema, qualifique no `run_query`: `SELECT ... FROM TREINA.TGFCAB`.

### A segunda camada de proteção é mais fraca no SQL Server

Além da validação da aplicação, cada consulta roda dentro de uma transação de leitura. **O que essa transação garante não é igual nos dois bancos** — e a diferença é real, não uma formalidade:

| Banco | Comando | O que o banco faz com uma escrita que escape da validação |
|-------|---------|-----------------------------------------------------------|
| Oracle | `SET TRANSACTION READ ONLY` | **Recusa a escrita.** O servidor devolve `ORA-01456` e nada é executado |
| SQL Server | `BEGIN TRANSACTION` + `ROLLBACK` sempre | **Executa a escrita** e depois a desfaz no rollback |

Não existe no SQL Server um equivalente ao `SET TRANSACTION READ ONLY` do Oracle. `BEGIN TRANSACTION` com rollback garantido é o mais próximo disponível, mas é uma proteção de natureza diferente: ela **desfaz**, não **impede**. Verificado nesta base de desenvolvimento — dentro dessa transação o SQL Server aceitou `SELECT ... INTO`, `UPDATE` e `INSERT` sem reclamar; só o rollback da aplicação desfez.

Na prática isso significa que, no SQL Server:

- uma escrita chega a rodar no servidor antes de ser desfeita — com todos os efeitos colaterais que isso implica (triggers disparam, sequências e `IDENTITY` avançam, locks são tomados);
- se o processo do MCP morrer entre a escrita e o rollback, o SQL Server desfaz a transação ao derrubar a conexão — mas isso depende do servidor perceber a queda, não de a escrita ter sido barrada;
- a defesa que de fato impede a escrita é o **privilégio do login**.

> **Recomendação para SQL Server:** conecte o MCP com um login mapeado apenas em `db_datareader` no database do Sankhya. É a única camada que **impede** a escrita em vez de desfazê-la, e é o que torna a proteção comparável à do Oracle. No Oracle a mesma recomendação vale (um usuário sem privilégio de escrita cobre o caso da função com `AUTONOMOUS_TRANSACTION`), mas lá o `READ ONLY` já cobre o caso comum sozinho.

---

## Equivalências de catálogo entre os bancos

As tools respondem a mesma coisa nos dois bancos, lendo catálogos diferentes:

| Informação | Oracle | SQL Server |
|-----------|--------|------------|
| Colunas, tipos e nulabilidade | `ALL_TAB_COLUMNS` (`DATA_TYPE`, `DATA_LENGTH`, `DATA_PRECISION`, `DATA_SCALE`, `NULLABLE`) | `INFORMATION_SCHEMA.COLUMNS` (`DATA_TYPE`, `CHARACTER_MAXIMUM_LENGTH`, `NUMERIC_PRECISION`, `NUMERIC_SCALE`, `IS_NULLABLE`) |
| Lista de tabelas | `ALL_TABLES` | `INFORMATION_SCHEMA.TABLES` (`TABLE_TYPE = 'BASE TABLE'`) |
| Contagem de linhas | `ALL_TABLES.NUM_ROWS` | soma de `sys.partitions.rows` (`index_id IN (0,1)`) |
| Comentário de tabela/coluna | `ALL_TAB_COMMENTS` / `ALL_COL_COMMENTS` | `sys.extended_properties` com `name = 'MS_Description'` |
| Índices | `ALL_INDEXES` + `ALL_IND_COLUMNS` | `sys.indexes` + `sys.index_columns` + `sys.columns` |
| Foreign keys | `ALL_CONSTRAINTS` + `ALL_CONS_COLUMNS` | `sys.foreign_keys` + `sys.foreign_key_columns` |
| Schema do objeto | `OWNER` | `TABLE_SCHEMA` |
| Schemas de sistema, excluídos | `SYS`, `SYSTEM`, `DBSNMP`, `OUTLN` | `sys`, `INFORMATION_SCHEMA`, `guest` |
| Limite de linhas da amostra | `WHERE ROWNUM <= :1` | `SELECT TOP (%s) *` |
| Prefixo de módulo (`list_modules`) | `REGEXP_SUBSTR` não existe no SQL Server | os 3 primeiros caracteres do nome, agrupados em Python — mesmo caminho para os dois bancos |
| Plano de execução (`validate_query`) | `EXPLAIN PLAN` + `PLAN_TABLE` | `SET SHOWPLAN_ALL ON` (devolve o plano estimado sem executar a query) |
| Transação de leitura | `SET TRANSACTION READ ONLY` | `BEGIN TRANSACTION` + rollback — **não é equivalente**, ver [Segurança](#a-segunda-camada-de-proteção-é-mais-fraca-no-sql-server) |

Notas:

- O **dicionário Sankhya (`TDDINS`, `TDDCAM`, `TDDOPC`, `TDDLIG`)** é da aplicação, não do catálogo: as queries que o usam (`describe_table`, `get_foreign_keys`, `search_entities`, resolução de EntityName) são idênticas nos dois bancos — só o placeholder de bind muda (`:1` no Oracle, `%s` no `pymssql`).
- As opções de campo **não são agregadas em SQL**: `LISTAGG` (Oracle) e `STRING_AGG` (SQL Server) divergem, então a junção campo↔domínio acontece em Python, como já era feito no `list_modules`. Um caminho de código só para os dois bancos.
- `TDDOPC.ORDEM` é nula na maioria das linhas e os bancos discordam sobre onde o nulo entra na ordenação (Oracle joga para o fim, SQL Server para o começo). A query força a mesma ordem nos dois com um `CASE`.
- **Comentários de coluna vêm vazios nos dois bancos** nas bases distribuídas pela Sankhya (0 de 69.782 colunas no Oracle; nenhuma `MS_Description` no SQL Server). É por isso que a descrição exibida vem do dicionário, com o comentário do catálogo apenas como reserva.
- `NULLABLE` sai como `Y`/`N` no Oracle e `YES`/`NO` no SQL Server; a saída **normaliza para `S`/`N`** nos dois. Tipo, tamanho, precisão e escala são colapsados numa célula só (`NUMBER(15,2)`, `varchar(max)`), o que também esconde a diferença entre `DATA_LENGTH` e `CHARACTER_MAXIMUM_LENGTH`.
- `list_modules` agrupa pelo **prefixo de 3 caracteres** (`TGFCAB`, `TGFITE` e `TGFPAR` contam para `TGF`), que é a convenção de nomenclatura do Sankhya; tabelas customizadas caem em `AD_`. Prefixo com uma tabela só fica de fora.
- O **schema** é tratado como dado nos dois bancos, nunca fixado na query: na base `jiva` distribuída pela Sankhya as tabelas ficam em `SANKHYA` (não em `dbo`). Quando a mesma tabela aparece em mais de um schema, o `describe_table` escolhe o do usuário conectado e avisa onde mais ela existe.

---

## Estrutura do projeto

```
sankhya-schema-mcp/
├── src/
│   ├── server.py          # Servidor MCP: tools, formatação e validação
│   ├── dialects.py        # Queries, conexão e transação por banco (Oracle/SQL Server)
│   ├── dbe.py             # Modo DBE: login no Sankhya e consultas pelo DB Explorer
│   ├── api.py             # Modo API: o mesmo DB Explorer, pelo gateway oficial (api.sankhya.com.br)
│   ├── clients.py         # Clientes: cadastro (clients.json), seleção e cliente ativo da chamada
│   ├── updates.py         # Consulta de versão publicada e aviso de atualização
│   └── version.py         # Versão do projeto (fonte única)
├── tools/
│   ├── release.sh         # Validador de publicação (Linux/macOS)
│   └── release.ps1        # Validador de publicação (Windows)
├── instantclient/         # Oracle Instant Client (baixado pelo setup)
├── .venv/                 # Ambiente virtual Python (criado pelo setup)
├── .env                   # Credenciais do banco, do DBE e do gateway API (não versionado)
├── .env.example           # Modelo de credenciais
├── clients.json           # Cadastro de clientes, com o modo de cada um (não versionado)
├── clients.example.json   # Modelo do cadastro de clientes (direct, dbe e api)
├── start.ps1              # Script de inicialização (Windows)
├── start.sh               # Script de inicialização (Linux)
├── setup.ps1              # Instalador automático (Windows)
├── setup.sh               # Instalador automático (Linux)
├── requirements.txt       # Dependências Python (Oracle, padrão)
├── requirements-sqlserver.txt  # Driver do SQL Server (opcional)
├── test_server.py         # Autoteste das funções puras (não requer banco)
├── CHANGELOG.md           # Histórico de versões
└── INSTALACAO.md          # Guia detalhado de instalação
```

---

## Versões e atualização

A versão instalada fica em `src/version.py` e o histórico em
[`CHANGELOG.md`](CHANGELOG.md). Cada release é publicada como tag `vX.Y.Z`.

### Como saber que saiu versão nova

O servidor consulta as tags publicadas **no boot** e, havendo versão maior,
avisa você na primeira resposta da conversa. A consulta tem cache de 24h e
timeout de 2s; sem rede, sem `git` ou sem acesso ao repositório, o servidor
sobe normalmente e apenas não avisa.

Para consultar na hora, com o detalhe do que mudou:

```
check_updates
```

### Como atualizar

```bash
cd <pasta-do-mcp>
git pull
```

Depois reinicie o cliente MCP. Se o CHANGELOG mencionar dependência nova, rode
também a instalação de dependências.

O `start.sh` e o `start.ps1` fazem as duas coisas sozinhos a cada inicialização.

### Publicando uma versão (mantenedor)

**Toda release publica release notes.** É padrão do projeto, e o processo
recusa publicar sem elas.

1. Escreva a seção da nova versão no [`CHANGELOG.md`](CHANGELOG.md), no topo,
   descrevendo o que mudou.
2. Atualize `__version__` em `src/version.py` com a mesma versão.
3. Rode o validador:

```bash
# Linux/macOS
tools/release.sh            # valida e cria a tag localmente
tools/release.sh --push     # valida, cria e publica

# Windows
pwsh tools/release.ps1
pwsh tools/release.ps1 -Push
```

O script recusa publicar quando:

| Guard | Motivo |
|---|---|
| working tree suja | arquivo não commitado não entra na tag |
| `src/version.py` ≠ topo do CHANGELOG | a nota publicada não seria a da versão |
| **seção da versão vazia** | release sem nota não diz ao cliente o que mudou |
| tag já existe (local ou `origin`) | remarcar tag some com a diferença para quem já atualizou |
| testes falhando | última porta antes de a versão virar pública |

Publicar exige o passo explícito (`--push`/`-Push`): uma tag no `origin` é
irreversível na prática, porque outro clone pode já tê-la buscado.

### Como as release notes são geradas

O push de uma tag `v*` dispara [`.github/workflows/release.yml`], que extrai a
seção correspondente do CHANGELOG e publica o release no GitHub com ela como
corpo. O gatilho é a **tag**, não o script: uma tag empurrada à mão
(`git push origin v1.3.0`) também gera as notas.

O CHANGELOG é a fonte única — o mesmo texto alimenta o release no GitHub e a
tool `check_updates`. Se a seção estiver ausente ou vazia, o workflow falha em
vez de publicar um release sem explicação.

```bash
# Ver as notas de uma versão sem publicar nada
python tools/release_notes.py 1.2.1
```

[`.github/workflows/release.yml`]: .github/workflows/release.yml

---

## Ambiente de Desenvolvimento Local

### Banco de Dados com Docker

A Sankhya distribui as duas imagens em
[developer.sankhya.com.br](https://developer.sankhya.com.br/docs/01_ambiente.md).
Escolha uma e aponte o `SANKHYA_DB_TYPE` para ela.

#### Oracle — `skdev-oracle`

##### Criando o volume de dados

Antes de iniciar o container, crie um volume para garantir a persistência dos dados:

```bash
docker volume create skdev-oracle-volume
```

##### Iniciando o container

```bash
docker run -d --name skdev-oracle --shm-size=1g -p 1521:1521 -p 5500:5500 -v skdev-oracle-volume:/opt/oracle/oradata sankhyaimages/skdev-oracle:1.1.0
```

> ⚠️ A primeira inicialização pode levar de 20 a 30 minutos. Acompanhe o progresso com: `docker logs -f skdev-oracle`.

##### Credenciais de conexão

Use estas credenciais para conectar ao banco a partir do WPM ou de um cliente de banco de dados:

| Endereço | Porta | SID | Usuário | Senha |
|---|---|---|---|---|
| `localhost` | `1521` | `XE` | `SANKHYA` | `developer` |

##### Parar e reiniciar o container

```bash
docker stop skdev-oracle    # parar
docker start skdev-oracle   # reiniciar
```

#### SQL Server — `skdev-mssql`

##### Criando o volume de dados

Antes de iniciar o container, crie um volume para garantir a persistência dos dados:

```bash
docker volume create skdev-mssql-volume
```

##### Iniciando o container
```bash
docker run -d --name skdev-mssql -p 1433:1433 -v skdev-mssql-volume:/var/opt/mssql sankhyaimages/skdev-mssql:1.1.0
```

> ⚠️ A primeira inicialização também leva de 20 a 30 minutos. Acompanhe com: `docker logs -f skdev-mssql`.
> O container está pronto quando o log mostra `SQL Server is now ready for client connections`.

##### Credenciais de conexão

| Endereço | Porta | Database | Usuário | Senha |
|---|---|---|---|---|
| `localhost` | `1433` | `jiva` | `SANKHYA` | `developer` |

Configuração correspondente no `.env`:
```ini
SANKHYA_DB_TYPE=sqlserver
SANKHYA_DB_PORT=1433
SANKHYA_DB_DATABASE=jiva
```

##### Parar e reiniciar o container

```bash
docker stop skdev-mssql    # parar
docker start skdev-mssql   # reiniciar
```

---

### Servidor de Aplicação (WildFly)

Faça o download do [WildFly 23.0](https://downloads.sankhya.com.br/downloads?app=WildFly&c=1) e extraia em um local de fácil acesso (ex: `C:\wildfly` ou `/home/user/wildfly`).

Inicie o servidor a partir da pasta `bin` do WildFly:

- Windows:
```bash
.\standalone.bat
```

- Linux:
```bash
./standalone.sh
```

Para manuais detalhados de instalação:
- [Manual de Instalação em Linux](https://ajuda.sankhya.com.br/hc/pt-br/articles/360045547894-Manual-de-Instala%C3%A7%C3%A3o-Sankhya-Om-em-Ambiente-Linux#Configura%C3%A7%C3%A3odoWildfly)
- [Manual de Instalação em Windows](https://ajuda.sankhya.com.br/hc/pt-br/articles/360045695134-Manual-de-Instala%C3%A7%C3%A3o-Sankhya-Om-em-Ambiente-Windows)

---

### Configuração do WPM e Sankhya OM

1. Acesse o WPM no navegador: `http://localhost:8080/wpm/`
2. A senha padrão no primeiro acesso é `admin` — você será solicitado a alterá-la.
3. Na tela de configuração, insira os dados de conexão do banco configurado no Docker.
4. Após a conexão, o WPM permitirá que você baixe e instale a versão desejada do Sankhya OM. Escolha sempre a versão mais recente disponível.
5. Siga o processo de instalação. Ao final, seu ambiente estará pronto.

---

## Licença

Uso interno para parceiros e desenvolvedores Sankhya.
