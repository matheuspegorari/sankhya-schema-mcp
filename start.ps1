function Import-EnvFile($path) {
    if (-not (Test-Path $path)) { return $false }
    Get-Content $path | ForEach-Object {
        $line = $_.Trim()
        if ($line -and !$line.StartsWith("#")) {
            $parts = $line -split "=", 2
            if ($parts.Length -eq 2) {
                $key = $parts[0].Trim()
                $value = $parts[1].Trim()
                Set-Item -Path "env:$key" -Value $value
            }
        }
    }
    return $true
}

# Roda um programa com stdin fechado e a saida toda no stderr: stdin e stdout
# sao o protocolo MCP. Devolve $true se terminou com codigo 0 dentro do limite.
function Invoke-NoStderr($programa, $argumentos, $limiteMs = -1) {
    $info = [System.Diagnostics.ProcessStartInfo]::new($programa)
    foreach ($argumento in $argumentos) { $info.ArgumentList.Add($argumento) }
    $info.UseShellExecute = $false
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.Environment["GIT_TERMINAL_PROMPT"] = "0"
    $info.Environment["GCM_INTERACTIVE"] = "never"
    $processo = [System.Diagnostics.Process]::Start($info)
    $processo.StandardInput.Close()
    $saida = $processo.StandardOutput.ReadToEndAsync()
    $erro = $processo.StandardError.ReadToEndAsync()
    if (-not $processo.WaitForExit($limiteMs)) { $processo.Kill($true); return $false }
    [Console]::Error.Write($saida.Result + $erro.Result)
    return $processo.ExitCode -eq 0
}

function Update-Servidor {
    $python = Join-Path $PSScriptRoot ".venv\Scripts\python.exe"
    $marca = Join-Path $PSScriptRoot ".venv\.requirements-instalados"
    if (-not (Invoke-NoStderr "git" @("-C", $PSScriptRoot, "pull", "--ff-only", "--quiet") 8000)) {
        [Console]::Error.WriteLine("[sankhya-schema] nao atualizou; subindo a versao instalada.")
    }

    # A marca so e gravada se o pip terminar: instalacao interrompida e refeita.
    $atual = (Get-Content (Join-Path $PSScriptRoot "requirements*.txt") -Raw) -join ""
    if ((Test-Path $marca) -and ([IO.File]::ReadAllText($marca) -ceq $atual)) { return }
    $pip = @("-m", "pip", "install", "--quiet", "-r")
    if (-not (Invoke-NoStderr $python ($pip + (Join-Path $PSScriptRoot "requirements.txt")))) { return }
    if (Invoke-NoStderr $python @("-c", "import importlib.util,sys; sys.exit(importlib.util.find_spec('pymssql') is None)")) {
        if (-not (Invoke-NoStderr $python ($pip + (Join-Path $PSScriptRoot "requirements-sqlserver.txt")))) { return }
    }
    [IO.File]::WriteAllText($marca, $atual)
}

# Atualiza pelo git a cada inicializacao, antes dos .env (um .sankhya-mcp.env de
# projeto nao pode influenciar git nem pip). Qualquer falha sobe a versao instalada.
try {
    # Varias sessoes sobem juntas: uma atualiza, as outras esperam.
    $trava = [System.Threading.Mutex]::new($false, "sankhya-schema-mcp-atualizacao")
    $minha = $false
    try { $minha = $trava.WaitOne(30000) }
    catch [System.Threading.AbandonedMutexException] { $minha = $true }
    if ($minha) {
        try { Update-Servidor } finally { $trava.ReleaseMutex() }
    }
} catch {
    [Console]::Error.WriteLine("[sankhya-schema] falha ao atualizar: $_")
}

# Caminhos dos arquivos de configuracao
$generalEnv = Join-Path $PSScriptRoot ".env"           # geral (base/defaults)
$projectEnv = Join-Path $PWD ".sankhya-mcp.env"        # por projeto (override)

# 1. Carrega o .env geral primeiro (base)
Import-EnvFile $generalEnv | Out-Null
# 2. Carrega o .env do projeto por cima (sobrescreve o que diferir)
Import-EnvFile $projectEnv | Out-Null

& "$PSScriptRoot\.venv\Scripts\python.exe" "$PSScriptRoot\src\server.py"
