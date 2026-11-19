#!/usr/bin/env bash
# Линтер Spacely: SwiftLint с правилами проекта из .swiftlint.yml.
# Запустите `scripts/lint.sh help`, чтобы увидеть все режимы.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

usage() {
    cat <<'EOF'
Использование: scripts/lint.sh [--fix] [--all | файл…]

  scripts/lint.sh               проверить Swift-файлы, изменённые относительно HEAD, и новые
  scripts/lint.sh --all         проверить весь проект
  scripts/lint.sh файл…         проверить только эти файлы
  --fix                         сначала исправить: swift-format (.swift-format), затем правила
                                проекта ({} → { }, обёртка свойства — на строку выше); потом проверить

Правила — в .swiftlint.yml. Коды выхода: 0 — чисто, 1 — есть нарушения, 2 — линтер не запустился.
swift-format напрямую не запускайте: он схлопывает «{ }» в «{}». Форматирование — scripts/lint.sh --fix.
EOF
}

fix=false
all=false
files=()
for arg in "$@"; do
    case "$arg" in
        --fix) fix=true ;;
        --all) all=true ;;
        -h | --help | help)
            usage
            exit 0
            ;;
        -*)
            echo "Неизвестный флаг: $arg" >&2
            usage >&2
            exit 2
            ;;
        *) files+=("$arg") ;;
    esac
done

python3 scripts/analytics-catalog.py --check

if ! command -v swiftlint >/dev/null 2>&1; then
    echo "SwiftLint не найден. Установка: brew install swiftlint" >&2
    exit 2
fi

# Те же файлы, что included/excluded в .swiftlint.yml.
in_scope() {
    case "$1" in
        Tuist/.build/* | Derived/*) return 1 ;;
        App/*.swift | Modules/*.swift | Tuist/*.swift | Project.swift | Tuist.swift) return 0 ;;
        *) return 1 ;;
    esac
}

add_in_scope() {
    while IFS= read -r -d '' file; do
        if [ -f "$file" ] && in_scope "$file"; then
            files+=("$file")
        fi
    done
}

if $all; then
    add_in_scope < <(git ls-files -z --cached --others --exclude-standard -- '*.swift')
elif [ ${#files[@]} -eq 0 ]; then
    add_in_scope < <(
        git diff -z --name-only --diff-filter=d HEAD -- '*.swift'
        git ls-files -z --others --exclude-standard -- '*.swift'
    )
    if [ ${#files[@]} -eq 0 ]; then
        echo "Линтер: изменённых Swift-файлов нет."
        exit 0
    fi
fi

if $fix; then
    report="$(mktemp -t spacely-lint)"
    trap 'rm -f "$report"' EXIT
    # Правила-регулярки SwiftLint не чинит — это делает scripts/lint-autofix.py по JSON-отчёту.
    autofix() {
        swiftlint lint --quiet --reporter json "${files[@]}" >"$report" || true
        python3 "$ROOT/scripts/lint-autofix.py" "$report" "$@"
    }
    swiftlint lint --quiet --fix "${files[@]}" || true
    # Обёртки свойств — до swift-format: он выровняет отступ новой строки.
    autofix property_wrapper_on_own_line
    swift format -i --parallel "${files[@]}"
    # swift-format схлопывает «{ }» в «{}» — возвращаем пробел.
    autofix
fi

status=0
swiftlint lint --strict --quiet --reporter relative-path "${files[@]}" || status=$?
case $status in
    0) echo "Линтер: нарушений нет (проверено файлов: ${#files[@]})." ;;
    2 | 3)
        echo "Линтер нашёл нарушения. Исправить автоматически, что можно: scripts/lint.sh --fix" >&2
        exit 1
        ;;
    *)
        echo "SwiftLint завершился с кодом $status." >&2
        exit 2
        ;;
esac
