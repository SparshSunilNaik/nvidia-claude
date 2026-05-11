<#
.SYNOPSIS
  Install nvidia-claude on Windows.
#>

[CmdletBinding()]
param(
  [string]$InstallDir = $(if ($env:NVIDIA_CLAUDE_HOME) { $env:NVIDIA_CLAUDE_HOME } else { Join-Path $env:LOCALAPPDATA "nvidia-claude" }),
  [string]$BinDir = $(Join-Path $env:USERPROFILE "bin"),
  [string]$Python = ""
)

$ErrorActionPreference = "Stop"
$RepoDir = Split-Path -Parent $MyInvocation.MyCommand.Path

function Info([string]$Message) {
  Write-Host "==> $Message" -ForegroundColor Cyan
}

function Warn([string]$Message) {
  Write-Warning $Message
}

function Fail([string]$Message) {
  Write-Error $Message
  exit 1
}

function Find-Python {
  if ($Python) {
    $cmd = Get-Command $Python -ErrorAction SilentlyContinue
    if (-not $cmd) { Fail "Python executable not found: $Python" }
    return $cmd.Source
  }

  foreach ($candidate in @("py", "python", "python3")) {
    $cmd = Get-Command $candidate -ErrorAction SilentlyContinue
    if (-not $cmd) { continue }

    if ($candidate -eq "py") {
      try {
        & py -3.11 --version *> $null
        if ($LASTEXITCODE -eq 0) { return "py -3.11" }
      } catch {}
      try {
        & py -3 --version *> $null
        if ($LASTEXITCODE -eq 0) { return "py -3" }
      } catch {}
    } else {
      try {
        $version = & $candidate -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')"
        if ([version]$version -ge [version]"3.11") { return $cmd.Source }
      } catch {}
    }
  }

  Fail "Python 3.11+ not found. Install it from https://www.python.org/downloads/windows/ and rerun install.ps1."
}

function Invoke-Python([string]$PythonCommand, [string[]]$Arguments) {
  if ($PythonCommand.StartsWith("py ")) {
    $parts = $PythonCommand.Split(" ", 2)
    & $parts[0] $parts[1] @Arguments
  } else {
    & $PythonCommand @Arguments
  }
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

function Ensure-ClaudeCode {
  if (-not (Get-Command claude -ErrorAction SilentlyContinue)) {
    Warn "Claude Code was not found on PATH. Install it with: npm install -g @anthropic-ai/claude-code"
  }
}

function Add-BinToUserPath([string]$PathToAdd) {
  $current = [Environment]::GetEnvironmentVariable("Path", "User")
  $parts = if ($current) { $current.Split(";", [System.StringSplitOptions]::RemoveEmptyEntries) } else { @() }
  if ($parts -notcontains $PathToAdd) {
    $newPath = if ($current) { "$current;$PathToAdd" } else { $PathToAdd }
    [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
    Warn "$PathToAdd was added to your user PATH. Open a new terminal before running nvidia-claude by name."
  }
}

Info "Installing nvidia-claude for Windows"
Ensure-ClaudeCode

$PythonCommand = Find-Python
Info "Using Python: $PythonCommand"

Info "Creating $InstallDir"
New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
New-Item -ItemType Directory -Force -Path $BinDir | Out-Null

Info "Creating virtualenv"
Invoke-Python $PythonCommand @("-m", "venv", (Join-Path $InstallDir "venv"))
$VenvPython = Join-Path $InstallDir "venv\Scripts\python.exe"
& $VenvPython -m pip install --upgrade pip setuptools wheel
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $VenvPython -m pip install "litellm[proxy]" openai pyyaml
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Info "Installing LiteLLM config"
Copy-Item -Force (Join-Path $RepoDir "templates\config.yaml") (Join-Path $InstallDir "config.yaml")

$EnvFile = Join-Path $InstallDir ".env"
if (-not (Test-Path $EnvFile)) {
  Info "Creating env file at $EnvFile"
  Copy-Item -Force (Join-Path $RepoDir "templates\.env.example") $EnvFile
  Warn "Edit $EnvFile and set NVIDIA_API_KEY before running nvidia-claude."
} else {
  Info "Keeping existing $EnvFile"
}

Info "Installing PowerShell wrapper"
$WrapperTarget = Join-Path $BinDir "nvidia-claude.ps1"
Copy-Item -Force (Join-Path $RepoDir "bin\nvidia-claude.ps1") $WrapperTarget

# Convenience .cmd shim so users can run `nvidia-claude` from cmd.exe or PowerShell.
$CmdShim = Join-Path $BinDir "nvidia-claude.cmd"
@"
@echo off
where pwsh >nul 2>nul
if %errorlevel%==0 (
  pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0nvidia-claude.ps1" %*
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0nvidia-claude.ps1" %*
)
if errorlevel 1 exit /b %errorlevel%
"@ | Set-Content -Encoding ASCII $CmdShim

Add-BinToUserPath $BinDir

Info "Installed. Next steps:"
Write-Host "1. Edit $EnvFile and set NVIDIA_API_KEY"
Write-Host "2. Open a new terminal if PATH was updated"
Write-Host "3. Run: nvidia-claude --print \"Reply with exactly WINDOWS_OK\""
