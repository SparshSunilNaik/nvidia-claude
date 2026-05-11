#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="${NVIDIA_CLAUDE_HOME:-$HOME/.local/share/nvidia-claude}"
BIN_DIR="${NVIDIA_CLAUDE_BIN_DIR:-$HOME/bin}"
PYTHON_BIN="${PYTHON_BIN:-}"

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
fail() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

find_python() {
  if [[ -n "$PYTHON_BIN" ]]; then
    command -v "$PYTHON_BIN" >/dev/null 2>&1 || fail "PYTHON_BIN=$PYTHON_BIN not found"
    echo "$PYTHON_BIN"
    return
  fi

  for candidate in python3.12 python3.11 python3; do
    if command -v "$candidate" >/dev/null 2>&1; then
      if "$candidate" - <<'PY' >/dev/null 2>&1
import sys
raise SystemExit(0 if sys.version_info >= (3, 11) else 1)
PY
      then
        echo "$candidate"
        return
      fi
    fi
  done

  fail "Python 3.11+ not found. On macOS, try: brew install python@3.11"
}

main() {
  command -v curl >/dev/null 2>&1 || fail "curl is required"
  command -v claude >/dev/null 2>&1 || warn "Claude Code not found on PATH. Install with: npm install -g @anthropic-ai/claude-code"

  PY="$(find_python)"
  info "Using Python: $($PY --version 2>&1)"

  info "Creating $BASE"
  mkdir -p "$BASE" "$BIN_DIR"
  chmod 700 "$BASE" || true

  info "Creating virtualenv"
  "$PY" -m venv "$BASE/venv"
  "$BASE/venv/bin/python" -m pip install --upgrade pip setuptools wheel
  "$BASE/venv/bin/python" -m pip install 'litellm[proxy]' openai pyyaml

  info "Installing LiteLLM config"
  cp "$REPO_DIR/templates/config.yaml" "$BASE/config.yaml"

  if [[ ! -f "$BASE/.env" ]]; then
    info "Creating env file at $BASE/.env"
    cp "$REPO_DIR/templates/.env.example" "$BASE/.env"
    chmod 600 "$BASE/.env"
    warn "Edit $BASE/.env and set NVIDIA_API_KEY before running nvidia-claude."
  else
    info "Keeping existing $BASE/.env"
    chmod 600 "$BASE/.env" || true
  fi

  info "Installing nvidia-claude command to $BIN_DIR/nvidia-claude"
  cp "$REPO_DIR/bin/nvidia-claude" "$BIN_DIR/nvidia-claude"
  chmod +x "$BIN_DIR/nvidia-claude"

  case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *)
      warn "$BIN_DIR is not currently on PATH. Add this to your shell profile:"
      echo "export PATH=\"$BIN_DIR:\$PATH\""
      ;;
  esac

  info "Installed. Next steps:"
  echo "1. Edit $BASE/.env and set NVIDIA_API_KEY"
  echo "2. Run: $BIN_DIR/nvidia-claude --print 'Reply with exactly OK'"
}

main "$@"
