#!/usr/bin/env bash
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Atualiza pelo git a cada inicialização. Roda antes dos .env (um .sankhya-mcp.env
# de projeto não pode influenciar git nem pip) e sem tocar em stdin/stdout, que
# são o protocolo MCP. Qualquer falha sobe a versão instalada.
atualizar() {
    local marca="$DIR/.venv/.requirements-instalados" limite=""
    # Várias sessões sobem juntas: uma atualiza, as outras esperam.
    command -v flock >/dev/null && { flock -w 30 9 || return 0; }
    command -v timeout >/dev/null && limite="timeout 8"
    GIT_TERMINAL_PROMPT=0 $limite git -C "$DIR" pull --ff-only --quiet ||
        echo "[sankhya-schema] não atualizou; subindo a versão instalada."

    # A marca só é gravada se o pip terminar: instalação interrompida é refeita.
    cat "$DIR"/requirements*.txt | cmp -s - "$marca" && return 0
    "$DIR/.venv/bin/python" -m pip install --quiet -r "$DIR/requirements.txt" || return 0
    if "$DIR/.venv/bin/python" -c "import pymssql" 2>/dev/null; then
        "$DIR/.venv/bin/python" -m pip install --quiet -r "$DIR/requirements-sqlserver.txt" || return 0
    fi
    cat "$DIR"/requirements*.txt > "$marca"
}
( atualizar ) </dev/null 1>&2 9>"$DIR/.venv/.atualizacao.lock"

# Parser chave=valor — NÃO usa `source`: um .env de um repositório qualquer não
# deve executar comandos no host. Mesmo comportamento do Import-EnvFile do start.ps1.
load_env() {
    [ -f "$1" ] || return 0
    local line key value
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        case "$line" in
            ''|'#'*) continue ;;
        esac
        line="${line#export }"
        case "$line" in
            *=*) ;;
            *) continue ;;
        esac
        key="${line%%=*}"
        value="${line#*=}"
        key="${key%"${key##*[![:space:]]}"}"
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value%"${value##*[![:space:]]}"}"
        [[ $key =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
        case "$value" in
            \"*\") value="${value#\"}"; value="${value%\"}" ;;
            \'*\') value="${value#\'}"; value="${value%\'}" ;;
        esac
        export "$key=$value"
    done < "$1"
}

# 1. .env geral do MCP (base/defaults)
load_env "$DIR/.env"
# 2. .sankhya-mcp.env do projeto (override) — mesma ordem do start.ps1
load_env "$PWD/.sankhya-mcp.env"

export LD_LIBRARY_PATH="$DIR/instantclient:$LD_LIBRARY_PATH"
exec "$DIR/.venv/bin/python" "$DIR/src/server.py"
