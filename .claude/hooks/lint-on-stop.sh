#!/usr/bin/env bash
# Stop-хук Claude Code (.claude/settings.json): работа не закончена, пока линтер находит нарушения
# в изменённых Swift-файлах (scripts/lint.sh). Код 2 возвращает Claude вывод линтера, и он продолжает.
set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
cd "${CLAUDE_PROJECT_DIR:-$(dirname "$0")/../..}" || exit 0

input="$(cat)"

if ! command -v swiftlint >/dev/null 2>&1; then
    echo '{"systemMessage": "SwiftLint не установлен — линтер не запускался (brew install swiftlint)."}'
    exit 0
fi

status=0
output="$(scripts/lint.sh 2>&1)" || status=$?
[ $status -eq 0 ] && exit 0

# Линтер не запустился (а не нашёл нарушения), и Claude уже продолжал работу из-за этого хука —
# не держим его по кругу, а показываем ошибку пользователю.
if [ $status -ne 1 ] && printf '%s' "$input" | grep -Eq '"stop_hook_active" *: *true'; then
    message="$(printf 'Линтер не запустился (scripts/lint.sh, код %s):\n%s' "$status" "$output" | head -n 20)"
    python3 -c 'import json, sys; print(json.dumps({"systemMessage": sys.argv[1]}, ensure_ascii=False))' "$message"
    exit 0
fi

{
    echo "Линтер (scripts/lint.sh) не прошёл — работа не закончена. Исправь и проверь ещё раз."
    echo "scripts/lint.sh --fix сам форматирует и чинит {} и обёртки свойств; остальное — вручную."
    echo
    printf '%s\n' "$output" | head -n 60
    lines="$(printf '%s\n' "$output" | wc -l | tr -d ' ')"
    [ "$lines" -gt 60 ] && echo "… ещё строк: $((lines - 60)); весь вывод — scripts/lint.sh"
} >&2
exit 2
