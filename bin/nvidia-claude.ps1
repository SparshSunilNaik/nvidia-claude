#!/usr/bin/env pwsh
<#
.SYNOPSIS
  Run Claude Code through NVIDIA NIM via a local LiteLLM proxy on Windows.
#>

[CmdletBinding()]
param(
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$ClaudeArgs
)

$ErrorActionPreference = "Stop"

$Base = if ($env:NVIDIA_CLAUDE_HOME) { $env:NVIDIA_CLAUDE_HOME } else { Join-Path $env:LOCALAPPDATA "nvidia-claude" }
$EnvFile = Join-Path $Base ".env"
$ConfigFile = Join-Path $Base "config.yaml"
$VenvScripts = Join-Path $Base "venv\Scripts"
$LiteLLM = Join-Path $VenvScripts "litellm.exe"
if (-not (Test-Path $LiteLLM)) { $LiteLLM = Join-Path $VenvScripts "litellm-script.py" }
$Python = Join-Path $VenvScripts "python.exe"
$HostName = "127.0.0.1"
$Port = if ($env:NVIDIA_CLAUDE_PORT) { [int]$env:NVIDIA_CLAUDE_PORT } else { 4000 }
$LogFile = Join-Path $Base "proxy.log"
$ErrLogFile = Join-Path $Base "proxy.err.log"
$PidFile = Join-Path $Base "proxy.pid"

function Show-Usage {
  @"
nvidia-claude: run Claude Code through NVIDIA NIM via a local LiteLLM proxy

Usage:
  nvidia-claude [claude args...]
  nvidia-claude --print 'prompt'
  nvidia-claude --status
  nvidia-claude --stop
  nvidia-claude --restart
  nvidia-claude --logs
  nvidia-claude --help

Environment/key file:
  %LOCALAPPDATA%\nvidia-claude\.env must define NVIDIA_API_KEY.
"@
}

function Import-DotEnv {
  if (-not (Test-Path $EnvFile)) {
    Write-Error "Missing $EnvFile. Run .\install.ps1, then edit NVIDIA_API_KEY in that file."
  }

  Get-Content $EnvFile | ForEach-Object {
    $line = $_.Trim()
    if (-not $line -or $line.StartsWith("#")) { return }
    $idx = $line.IndexOf("=")
    if ($idx -lt 1) { return }
    $name = $line.Substring(0, $idx).Trim()
    $value = $line.Substring($idx + 1).Trim()
    if (($value.StartsWith('"') -and $value.EndsWith('"')) -or ($value.StartsWith("'") -and $value.EndsWith("'"))) {
      $value = $value.Substring(1, $value.Length - 2)
    }
    $value = $value.Replace('$NVIDIA_API_KEY', $env:NVIDIA_API_KEY)
    [Environment]::SetEnvironmentVariable($name, $value, "Process")
  }

  if (-not $env:NVIDIA_API_KEY -or $env:NVIDIA_API_KEY -eq "your-nvidia-api-key-here") {
    Write-Error "NVIDIA_API_KEY is missing or still set to placeholder in $EnvFile"
  }
  if (-not $env:NVIDIA_NIM_API_KEY) { $env:NVIDIA_NIM_API_KEY = $env:NVIDIA_API_KEY }
  if (-not $env:LITELLM_MASTER_KEY) { $env:LITELLM_MASTER_KEY = "sk-nvidia-claude-local" }
  if ($env:NVIDIA_CLAUDE_PORT) { $script:Port = [int]$env:NVIDIA_CLAUDE_PORT }
}

function Test-ProxyRunning {
  try {
    Invoke-RestMethod -Uri "http://$HostName`:$Port/v1/models" -Headers @{ Authorization = "Bearer $env:LITELLM_MASTER_KEY" } -TimeoutSec 2 | Out-Null
    return $true
  } catch {
    return $false
  }
}

function Stop-Proxy {
  if (Test-Path $PidFile) {
    $pidText = (Get-Content $PidFile -ErrorAction SilentlyContinue | Select-Object -First 1)
    if ($pidText -and ($pidText -match '^\d+$')) {
      $proc = Get-Process -Id ([int]$pidText) -ErrorAction SilentlyContinue
      if ($proc) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
      }
    }
    Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
  }
  Write-Error "Stopped NVIDIA Claude proxy if it was running." -ErrorAction Continue
}

function Start-Proxy {
  Import-DotEnv
  New-Item -ItemType Directory -Force -Path $Base | Out-Null

  if (-not (Test-Path $ConfigFile)) {
    Write-Error "Missing $ConfigFile. Run .\install.ps1 or copy templates\config.yaml there."
  }
  if (-not (Test-Path $Python)) {
    Write-Error "Missing Python venv at $Python. Run .\install.ps1."
  }
  if (Test-ProxyRunning) { return }

  Write-Error "Starting NVIDIA Claude proxy on http://$HostName`:$Port ..." -ErrorAction Continue

  $args = @("-m", "litellm", "--config", $ConfigFile, "--host", $HostName, "--port", "$Port")
  $proc = Start-Process -FilePath $Python -ArgumentList $args -WorkingDirectory $Base -RedirectStandardOutput $LogFile -RedirectStandardError $ErrLogFile -WindowStyle Hidden -PassThru
  Set-Content -Path $PidFile -Value $proc.Id

  for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 500
    if (Test-ProxyRunning) {
      Write-Error "Proxy ready." -ErrorAction Continue
      return
    }
  }

  Write-Error "Proxy failed to become ready. Last log lines:"
  if (Test-Path $LogFile) { Get-Content $LogFile -Tail 80 | Write-Error }
  if (Test-Path $ErrLogFile) { Get-Content $ErrLogFile -Tail 80 | Write-Error }
  exit 1
}

$first = if ($ClaudeArgs.Count -gt 0) { $ClaudeArgs[0] } else { $null }

switch ($first) {
  { $_ -in @("--help", "-h") } { Show-Usage; exit 0 }
  "--status" {
    Import-DotEnv
    if (Test-ProxyRunning) { "running: http://$HostName`:$Port" } else { "stopped" }
    exit 0
  }
  "--stop" { Stop-Proxy; exit 0 }
  "--restart" { Stop-Proxy; Start-Proxy; exit 0 }
  "--logs" {
    if (Test-Path $LogFile) { Get-Content $LogFile -Tail 120 }
    if (Test-Path $ErrLogFile) { Get-Content $ErrLogFile -Tail 120 }
    exit 0
  }
}

Start-Proxy

# Force Claude Code away from existing provider config for this wrapper only.
Remove-Item Env:CLAUDE_CODE_USE_BEDROCK -ErrorAction SilentlyContinue
Remove-Item Env:AWS_REGION -ErrorAction SilentlyContinue
Remove-Item Env:AWS_BEARER_TOKEN_BEDROCK -ErrorAction SilentlyContinue
Remove-Item Env:ANTHROPIC_MODEL -ErrorAction SilentlyContinue
$env:ANTHROPIC_BASE_URL = "http://$HostName`:$Port"
$env:ANTHROPIC_API_KEY = $env:LITELLM_MASTER_KEY

if ($first -eq "--print") {
  $promptArgs = if ($ClaudeArgs.Count -gt 1) { $ClaudeArgs[1..($ClaudeArgs.Count - 1)] } else { @() }
  $maxTurns = if ($env:CLAUDE_MAX_TURNS) { $env:CLAUDE_MAX_TURNS } else { "1" }
  $model = if ($env:CLAUDE_MODEL) { $env:CLAUDE_MODEL } else { "claude-opus-4-6" }
  & claude --bare --setting-sources '' -p @promptArgs --model $model --max-turns $maxTurns
  exit $LASTEXITCODE
}

$modelDefault = if ($env:CLAUDE_MODEL) { $env:CLAUDE_MODEL } else { "claude-opus-4-6" }
& claude --setting-sources '' --model $modelDefault @ClaudeArgs
exit $LASTEXITCODE
