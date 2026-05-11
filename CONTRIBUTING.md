# Contributing

Thanks for wanting to help with nvidia-claude.

For now, keep changes small and easy to review.

## Local checks

Run these before opening a PR:

```bash
bash -n bin/nvidia-claude
bash -n install.sh
```

If PowerShell is installed:

```powershell
[scriptblock]::Create((Get-Content -Raw "bin/nvidia-claude.ps1")) | Out-Null
[scriptblock]::Create((Get-Content -Raw "install.ps1")) | Out-Null
```

If ShellCheck is installed:

```bash
shellcheck bin/nvidia-claude install.sh
```

## Security

Do not commit real API keys, `.env`, logs, or screenshots containing secrets.

## Platform support

The first version is macOS-focused. Windows support should land as a separate commit with a PowerShell wrapper and installer.
