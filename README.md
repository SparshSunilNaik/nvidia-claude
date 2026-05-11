# nvidia-claude

Run Claude Code through NVIDIA NIM.

`nvidia-claude` is a tiny macOS-first wrapper around Claude Code + LiteLLM. It lets you use an NVIDIA NIM model as the backend for Claude Code by putting your NVIDIA API key in one local env file and running one command.

> Status: early prototype, macOS-focused. Windows support is planned for a follow-up commit.

## Why?

Claude Code is an excellent terminal coding agent, but it normally talks to Anthropic or configured enterprise providers. NVIDIA NIM exposes powerful coding models through an OpenAI-compatible API, including:

- `qwen/qwen3-coder-480b-a35b-instruct`

This project bridges the two by running a local LiteLLM proxy. Claude Code sends Anthropic-compatible requests to the local proxy, and LiteLLM forwards them to NVIDIA NIM.

## How it works

```text
Claude Code
   |
   | Anthropic-compatible /v1/messages
   v
nvidia-claude wrapper
   |
   | starts/checks local LiteLLM proxy
   v
LiteLLM on 127.0.0.1:4000
   |
   | NVIDIA NIM API key
   v
https://integrate.api.nvidia.com/v1
   |
   v
qwen/qwen3-coder-480b-a35b-instruct
```

## Features

- One command to launch Claude Code through NVIDIA NIM.
- Automatic local LiteLLM proxy startup.
- Local `.env` key storage with `chmod 600`.
- Helper commands: status, restart, stop, logs.
- Isolates itself from conflicting Claude Code Bedrock/Vertex/global settings.
- Drops Anthropic-only parameters NVIDIA NIM rejects, such as `output_config`.

## Requirements

- macOS for now
- Claude Code installed as `claude`
- Python 3.11+
- `curl`
- NVIDIA NIM API key

Install Claude Code if needed:

```bash
npm install -g @anthropic-ai/claude-code
```

Install Python 3.11 on macOS if needed:

```bash
brew install python@3.11
```

## Quick start

Clone the repo:

```bash
git clone https://github.com/YOUR_USERNAME/nvidia-claude.git
cd nvidia-claude
```

Install:

```bash
./install.sh
```

Edit your local key file:

```bash
nano ~/.local/share/nvidia-claude/.env
```

Set:

```bash
NVIDIA_API_KEY="your-nvidia-api-key-here"
```

Run a smoke test:

```bash
nvidia-claude --print 'Reply with exactly CLAUDE_NVIDIA_OK'
```

Expected:

```text
CLAUDE_NVIDIA_OK
```

Launch interactive Claude Code through NVIDIA NIM:

```bash
nvidia-claude
```

## Usage

One-shot prompt:

```bash
nvidia-claude --print 'Explain this repository'
```

Interactive session:

```bash
nvidia-claude
```

Pass Claude Code flags:

```bash
nvidia-claude --permission-mode plan
nvidia-claude --add-dir ../another-repo
nvidia-claude --print 'Review this repo' --output-format json
```

Helper commands:

```bash
nvidia-claude --status
nvidia-claude --restart
nvidia-claude --stop
nvidia-claude --logs
nvidia-claude --help
```

## Config files

The installer writes runtime files to:

```text
~/.local/share/nvidia-claude/
  .env
  config.yaml
  venv/
  proxy.log
  proxy.pid
```

The command is installed to:

```text
~/bin/nvidia-claude
```

If `~/bin` is not on your PATH, add this to `~/.zshrc` or your shell profile:

```bash
export PATH="$HOME/bin:$PATH"
```

## Environment variables

Runtime `.env` example:

```bash
NVIDIA_API_KEY="your-nvidia-api-key-here"
NVIDIA_NIM_API_KEY="$NVIDIA_API_KEY"
LITELLM_MASTER_KEY="sk-nvidia-claude-local"
NVIDIA_CLAUDE_MODEL="qwen/qwen3-coder-480b-a35b-instruct"
NVIDIA_CLAUDE_PORT="4000"
```

Optional overrides:

```bash
NVIDIA_CLAUDE_HOME="$HOME/.local/share/nvidia-claude"
NVIDIA_CLAUDE_BIN_DIR="$HOME/bin"
PYTHON_BIN="python3.11"
CLAUDE_MODEL="claude-opus-4-6"
CLAUDE_MAX_TURNS="1"
```

## LiteLLM model mapping

`templates/config.yaml` maps Claude Code model names to NVIDIA NIM:

```yaml
model_list:
  - model_name: claude-opus-4-6
    litellm_params: &nvidia_nim_backend
      model: nvidia_nim/qwen/qwen3-coder-480b-a35b-instruct
      api_base: https://integrate.api.nvidia.com/v1
      api_key: os.environ/NVIDIA_NIM_API_KEY
      additional_drop_params:
        - output_config
```

Important: use `nvidia_nim/...`, not `openai/...`, for this Anthropic-compatible proxy path.

## Verification

Check proxy status:

```bash
nvidia-claude --status
```

Check local model list without making an upstream generation call:

```bash
source ~/.local/share/nvidia-claude/.env
curl -fsS http://127.0.0.1:4000/v1/models \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY"
```

Test the Anthropic-compatible proxy directly:

```bash
source ~/.local/share/nvidia-claude/.env
curl -fsS http://127.0.0.1:4000/v1/messages \
  -H "x-api-key: $LITELLM_MASTER_KEY" \
  -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d '{"model":"claude-opus-4-6","max_tokens":20,"messages":[{"role":"user","content":"Reply with exactly PROXY_OK"}]}'
```

End-to-end:

```bash
nvidia-claude --print 'Reply with exactly CLAUDE_NVIDIA_OK'
```

## Why not LiteLLM /health?

LiteLLM’s `/health` endpoint can make live upstream model calls. On NVIDIA NIM trial/rate-limited keys, repeated health checks can burn quota or trigger 429s.

`nvidia-claude` uses `/v1/models` for readiness checks instead.

## Claude Code provider conflicts

Claude Code may already be configured globally for Bedrock, Vertex, or another provider. That can override `ANTHROPIC_BASE_URL` and break the proxy.

The wrapper avoids this by unsetting common provider env vars and launching Claude Code with:

```bash
--setting-sources ''
```

This keeps `nvidia-claude` isolated from your normal Claude Code setup.

## Troubleshooting

### `Failed to authenticate. API Error: 403`

Likely Claude Code is not using the local proxy, or the local LiteLLM key does not match.

Try:

```bash
nvidia-claude --restart
nvidia-claude --logs
nvidia-claude --print 'Reply exactly OK'
```

### `Unsupported parameter(s): output_config`

Ensure your config has:

```yaml
additional_drop_params:
  - output_config
```

### `429 Too Many Requests`

Your NVIDIA NIM key is rate-limited or trial quota is being hit. Avoid `/health`; use `/v1/models` for readiness checks.

### `python3.11: command not found`

Install Python 3.11:

```bash
brew install python@3.11
```

or run install with another Python 3.11+:

```bash
PYTHON_BIN=python3.12 ./install.sh
```

### Port 4000 already in use

```bash
lsof -nP -iTCP:4000 -sTCP:LISTEN
nvidia-claude --stop
```

## Security

- Never commit `.env`.
- Never commit `proxy.log`.
- Rotate keys that were pasted into public issues, commits, gists, screenshots, or chat transcripts.
- This tool binds LiteLLM to `127.0.0.1` only.
- The local `LITELLM_MASTER_KEY` is for your machine’s local Claude Code to proxy connection; your real NVIDIA key stays in `.env`.

## Roadmap

- [x] macOS prototype
- [x] installer script
- [x] safe `.env.example`
- [ ] GitHub Actions shellcheck
- [ ] Windows support
- [ ] Linux install docs
- [ ] model selection helper
- [ ] uninstall command
- [ ] npm package
- [ ] Homebrew formula

## Project structure

```text
nvidia-claude/
  bin/
    nvidia-claude
  templates/
    config.yaml
    .env.example
  install.sh
  README.md
  LICENSE
  .gitignore
```

## Windows support

Not in this first cut. The next commit should add a PowerShell wrapper and installer, probably:

```text
bin/nvidia-claude.ps1
install.ps1
templates/config.yaml
```

The architecture stays the same: Claude Code -> local LiteLLM proxy -> NVIDIA NIM.

## Credits

Built on top of:

- Claude Code by Anthropic
- LiteLLM by BerriAI
- NVIDIA NIM
- Qwen Coder models

## License

MIT

## Tiny emotional support section

If this gets 1k stars, we pretend it was obvious all along.
If it gets 10 stars, it was still worth it because it works on our machines.
