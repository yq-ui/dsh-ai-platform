#!/usr/bin/env bash
# 在本目录构建 DSH AI Platform APK（云端 GitHub Actions）
# 用法: ./build.sh [--no-runtime]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TOKEN_FILE="$HOME/.dsh/keys/github.token"
REPO="yq-ui/dsh-ai-platform"
WORKFLOW="build-apk.yml"

[ -s "$TOKEN_FILE" ] || { echo "缺少 GitHub token: $TOKEN_FILE" >&2; exit 1; }
export GITHUB_TOKEN="$(tr -d '\r\n' < "$TOKEN_FILE")"

ARGS=(--repo "$REPO" --workflow "$WORKFLOW" --ref main --name dsh-ai-platform-arm64.apk)
if [ "${1:-}" = "--no-runtime" ]; then
  ARGS+=(--no-runtime)
fi

exec python3 "$HOME/.dsh/skills/dsh-apk-build/scripts/build.py" "${ARGS[@]}"
