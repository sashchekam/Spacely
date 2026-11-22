#!/usr/bin/env bash
# Сборка, запуск и навигация Spacely в симуляторе — для разработки вручную и с Codex.
# Запустите `scripts/sim.sh help`, чтобы увидеть все команды.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT/.build"
# Всё, что читают или пишут процессы симулятора (тестовые бандлы, stdout приложения), держим
# вне репозитория: если он лежит в ~/Desktop или ~/Documents, macOS (TCC) не пускает туда
# xctest и launchd_sim — тесты падают с «Failed to create a bundle instance».
SIM_DATA="${SPACELY_SIM_DATA:-$HOME/Library/Developer/Xcode/DerivedData/Spacely-CLI}"
DERIVED="$SIM_DATA/DerivedData"
APP_LOG="$SIM_DATA/app.log"
LOGS="$BUILD_DIR/logs"
SHOTS="$BUILD_DIR/screenshots"
STATE_FILE="$BUILD_DIR/sim-device"
LAUNCH_FILE="$BUILD_DIR/sim-launch-flags"
# JSON for -SpacelyRemoteConfig from the last `run --config`; `open` relaunches with it too.
REMOTE_CONFIG_FILE="$BUILD_DIR/sim-launch-remote-config.json"
BUNDLE_ID="app.spacely.Spacely"
# Logger.subsystem в SpacelyCore (Logging/Logger+Spacely.swift).
LOG_SUBSYSTEM="Spacely"
SCHEME="Spacely"
# UI tests: without the Russian test language of the main scheme (see Project.swift).
UI_SCHEME="SpacelyUITests"
APP_PATH="$DERIVED/Build/Products/Debug-iphonesimulator/Spacely.app"

DEFAULT_DEVICE="${SPACELY_DEVICE:-iPhone 17 Pro}"
DEFAULT_OS="${SPACELY_OS:-26.0}"

mkdir -p "$LOGS" "$SHOTS" "$SIM_DATA"

usage() {
    cat <<'EOF'
Использование: scripts/sim.sh <команда> [опции]

Сборка и запуск
  build   [-d устройство] [-o iOS]          tuist generate + сборка; печатает только ошибки;
                                            после сборки обновляет каталоги строк модулей
                                            и печатает строки без перевода
  run     [-d …] [-o …] [-r маршрут] [--mock] [--access limited|denied|notDetermined]
          [--scenario empty-library|scanning|interrupted-queue]
          [--lang ru|en|es|de|fr|zh-Hans] [--config имя=значение]… [--log-actions]
          [--analytics] [--no-build] [--show]
                                            собрать, установить и запустить приложение;
                                            --scenario выбирает состояние и включает моки;
                                            --access (только с --mock) — доступ к галерее:
                                            баннер, заглушка или онбординг; --lang — язык
                                            интерфейса (без него — как выбрали система
                                            и настройки приложения); --config — переопределить
                                            параметр remote config на этот запуск
                                            (-SpacelyRemoteConfig), например demo_limit=3 или
                                            'demo_banner={"title":"Hi"}'; --analytics — Debug-
                                            сборка отправляет аналитику в Firebase, события видны
                                            в DebugView консоли (-SpacelyAnalytics YES
                                            -FIRDebugEnabled); Debug-сборка
  stop                                      завершить приложение
  test    [Модуль] [-o iOS]                 юнит-тесты модуля (без имени — все)
                                            прогоны в .build/results/test/
  uitest  [Тест] [-d …] [-o …]              UI-тесты (SpacelyUITests[/Класс/метод]);
                                            прогоны в .build/results/uitest/
  scenario <файл.json> [-d …] [-o …]         выполнить шаги JSON через XCUITest
  queue-uitest [-d …] [-o …]                 проверить восстановление очереди на временном
                                            симуляторе с синтетическими видео (нужен ffmpeg)
  calibrate [photo|video] [-o iOS]          сжать все файлы из Fixtures/ всеми пресетами и сравнить
                                            с прогнозом сканера; отчёты — .build/calibration/*.md
  integration [Тест] [-d …] [-o …]          тесты на настоящей галерее (SpacelyIntegrationTests[/Suite/тест]):
                                            выдаёт доступ (allow-photos), гоняет тесты в процессе
                                            приложения, затем LibraryDeletionUITests удаляет созданные
                                            ими файлы одним системным диалогом;
                                            прогоны в .build/results/integration/

Навигация и наблюдение (работают с последним запущенным устройством)
  open    <маршрут>                         перезапустить приложение сразу на экране маршрута
                                            (с флагами последнего run: --mock, --access, --lang, --scenario,
                                            --config, --log-actions, --analytics)
  url     <ссылка>                          открыть spacely://… как из другого приложения;
                                            iOS покажет диалог «Открыть в Spacely?»
  shot    [имя]                             скриншот в .build/screenshots/<имя>.png
  state                                     напечатать состояние AppFeature в stdout приложения
  shake                                     встряхнуть устройство — меню отладки (Debug-сборка)
  log     [N]                               последние N строк stdout приложения (дамп state,
                                            --log-actions)
  oslog   [-c категория] [--last 5m] [--debug] [-f]
                                            unified log приложения и виджета (Logger.<категория>):
                                            -c — часть имени категории (queue, scanner, nav…),
                                            --last — за сколько (30s, 10m, 1h), --debug — с уровнем
                                            debug, -f — следить в реальном времени

Симулятор
  devices                                   доступные симуляторы
  ui      <аргументы simctl ui>             appearance dark | content_size extra-large | …
  allow-photos [-d …] [-o …]                выдать полный доступ к галерее через системный диалог
                                            (UI-тест PhotoLibraryUITests) и проверить сканер
  privacy <grant|revoke|reset> [photos]     TCC-разрешение (по умолчанию photos); grant на PhotoKit
                                            не действует — используйте allow-photos; reset сбрасывает
                                            ответ на диалог (в том числе случайный отказ)
  media   <файлы…>                          добавить фото/видео в галерею симулятора

Маршруты: overview, onboarding, browser/<категория>, compare/<категория>?item=<id>,
settings, compress, compress/<категория>, progress, debug, debug/remote-config[?key=<имя>], debug/analytics. Категории: videos, large-videos,
raw, screenshots, photos. Полный список — Modules/Features/AppFeature/Sources/AppRoute.swift.

Устройство по умолчанию: "$DEFAULT_DEVICE", iOS $DEFAULT_OS
(переопределяется -d/-o или переменными SPACELY_DEVICE / SPACELY_OS). Если устройства
по умолчанию нет в выбранной версии iOS (-o 17.0), берётся первый iPhone этой версии.
Пример для iPad: scripts/sim.sh run -d "iPad Pro 13-inch (M4)" -r browser/videos --mock
EOF
}

die() { echo "error: $*" >&2; exit 1; }

# UDID по имени и версии iOS. Если это устройство по умолчанию и его нет в этой версии iOS
# (например, iPhone 17 Pro на iOS 17), берётся первый iPhone этой версии.
resolve_udid() {
    local name="$1" os="$2" fallback=""
    [[ "$name" == "$DEFAULT_DEVICE" ]] && fallback="iPhone"
    xcrun simctl list devices available -j | /usr/bin/python3 -c '
import json, sys
name, os_version, fallback = sys.argv[1], sys.argv[2], sys.argv[3]
runtime = "iOS-" + os_version.replace(".", "-")
devices = [d for key, ds in json.load(sys.stdin)["devices"].items() if key.endswith(runtime) for d in ds]
for device in devices:
    if device["name"] == name:
        print(device["udid"]); sys.exit(0)
if fallback:
    for device in devices:
        if device["name"].startswith(fallback):
            print("Нет \"%s\" с iOS %s — использую \"%s\"" % (name, os_version, device["name"]), file=sys.stderr)
            print(device["udid"]); sys.exit(0)
sys.exit(1)
' "$name" "$os" "$fallback" || die "нет симулятора \"$name\" с iOS $os (см. scripts/sim.sh devices)"
}

current_udid() {
    [[ -f "$STATE_FILE" ]] || die "сначала запустите приложение: scripts/sim.sh run"
    cat "$STATE_FILE"
}

boot() {
    local udid="$1"
    xcrun simctl bootstatus "$udid" -b >/dev/null
    echo "$udid" >"$STATE_FILE"
}

generate() {
    local log="${1:-$LOGS/generate.log}"
    (cd "$ROOT" && tuist generate --no-open >"$log" 2>&1) || {
        cat "$log"
        die "tuist generate завершился с ошибкой"
    }
}

# Печатает ошибки и предупреждения из нашего кода (без зависимостей).
report() {
    grep -E "(error|warning):" "$1" | grep -v -e "/Tuist/.build/" -e "/.build/DerivedData/" | sort -u | head -80 || true
}

build() {
    local udid="$1"
    generate
    local log="$LOGS/build.log"
    echo "Сборка ($SCHEME)…"
    if ! xcodebuild build \
        -workspace "$ROOT/Spacely.xcworkspace" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$udid" \
        -derivedDataPath "$DERIVED" -skipMacroValidation -quiet >"$log" 2>&1; then
        report "$log"
        die "сборка не прошла, полный лог: $log"
    fi
    report "$log"
    echo "Сборка прошла."
    sync_strings
}

# Переносит строки из кода в Localizable.xcstrings модулей (Xcode IDE делает это сам только
# для таргетов, где каталог лежит рядом с кодом; у статических фреймворков Tuist он в bundle-таргете),
# проставляет русские значения (иначе в бандле не будет ru.lproj) и печатает строки без перевода.
sync_strings() {
    local objects="$DERIVED/Build/Intermediates.noindex/Spacely.build/Debug-iphonesimulator"
    local catalog module dir catalogs=() before=() changed=() i
    for catalog in "$ROOT"/Modules/*/*/Resources/*.xcstrings "$ROOT"/App/Resources/*.xcstrings \
        "$ROOT"/App/Widgets/Resources/*.xcstrings; do
        [[ -f "$catalog" ]] || continue
        catalogs+=("$catalog")
        before+=("$(shasum "$catalog")")
        [[ "$(basename "$catalog")" == Localizable.xcstrings ]] || continue
        module="$(basename "$(dirname "$(dirname "$catalog")")")"
        [[ "$module" == "App" ]] && module="Spacely"
        [[ "$module" == "Widgets" ]] && module="SpacelyWidgets"
        dir="$objects/$module.build/Objects-normal/arm64"
        compgen -G "$dir/*.stringsdata" >/dev/null || continue
        xcrun xcstringstool sync "$catalog" --stringsdata "$dir"/*.stringsdata
    done
    /usr/bin/python3 "$ROOT/scripts/xcstrings.py" fill-source "${catalogs[@]}"
    for i in "${!catalogs[@]}"; do
        [[ "$(shasum "${catalogs[$i]}")" != "${before[$i]}" ]] && changed+=("${catalogs[$i]#"$ROOT"/}")
    done
    if [[ ${#changed[@]} -gt 0 ]]; then
        echo "Обновлены каталоги строк:"
        printf '  %s\n' "${changed[@]}"
    fi
    (cd "$ROOT" && /usr/bin/python3 scripts/xcstrings.py check "${catalogs[@]#"$ROOT"/}")
    return 0
}

# Итог тестов и причины падений из .xcresult.
summary() {
    [[ -d "$1" ]] || return 0
    local json="${2:-$LOGS/test-summary.json}"
    if ! xcrun xcresulttool get test-results summary --path "$1" >"$json" 2>/dev/null; then
        rm -f "$json"
        return 0
    fi
    /usr/bin/python3 - "$json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print("Результат: %s, прошло %s, упало %s, пропущено %s" % (
    d.get("result"), d.get("passedTests", 0), d.get("failedTests", 0), d.get("skippedTests", 0)))
for f in d.get("testFailures", []):
    print("\n✘ %s\n%s" % (f.get("testIdentifierString"), f.get("failureText")))
PY
}

test_artifact_dir() {
    local runs="$BUILD_DIR/results/$1" run
    shift
    mkdir -p "$runs" || return
    run="$(mktemp -d "$runs/$(date -u +%Y%m%dT%H%M%SZ).XXXXXX")" || return
    /usr/bin/python3 -c '
import json, sys
keys = ("test", "udid", "requestedDevice", "iOS")
print(json.dumps(dict(zip(keys, sys.argv[1:])), ensure_ascii=False, indent=2))
' "$@" >"$run/run.json" || return
    echo "$run"
}

cmd_build() {
    local device="$DEFAULT_DEVICE" os="$DEFAULT_OS"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -d) device="$2"; shift 2 ;;
            -o) os="$2"; shift 2 ;;
            *) die "неизвестная опция $1" ;;
        esac
    done
    build "$(resolve_udid "$device" "$os")"
}

cmd_run() {
    local device="$DEFAULT_DEVICE" os="$DEFAULT_OS" route="" mock="NO" log_actions="NO" access="-" lang="-"
    local do_build=1 show=0 configs=() analytics="NO" scenario="-"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -d) device="$2"; shift 2 ;;
            -o) os="$2"; shift 2 ;;
            -r) route="$2"; shift 2 ;;
            --mock) mock="YES"; shift ;;
            --analytics) analytics="YES"; shift ;;
            --access) access="$2"; shift 2 ;;
            --scenario)
                case "${2:-}" in
                    empty-library|scanning|interrupted-queue) scenario="$2"; mock="YES"; shift 2 ;;
                    *) die "--scenario: выберите empty-library, scanning или interrupted-queue" ;;
                esac ;;
            --lang) lang="$2"; shift 2 ;;
            --config)
                [[ "${2:-}" == *=* ]] || die "--config ждёт имя=значение, например demo_limit=3"
                configs+=("$2"); shift 2 ;;
            --log-actions) log_actions="YES"; shift ;;
            --no-build) do_build=0; shift ;;
            --show) show=1; shift ;;
            *) die "неизвестная опция $1" ;;
        esac
    done
    local udid
    udid="$(resolve_udid "$device" "$os")"
    boot "$udid"
    [[ $show -eq 1 ]] && open -a Simulator --args -CurrentDeviceUDID "$udid"
    [[ $do_build -eq 1 ]] && build "$udid"
    [[ -d "$APP_PATH" ]] || die "нет собранного приложения: $APP_PATH"
    xcrun simctl install "$udid" "$APP_PATH"
    echo "$mock $log_actions $access $lang $analytics $scenario" >"$LAUNCH_FILE"
    if [[ ${#configs[@]} -gt 0 ]]; then
        # Values stay strings: the app takes them as Firebase does (`RemoteConfigSnapshot.texts(fromJSON:)`).
        python3 -c 'import json, sys; print(json.dumps(dict(a.split("=", 1) for a in sys.argv[1:]), ensure_ascii=False))' \
            "${configs[@]}" >"$REMOTE_CONFIG_FILE"
    else
        rm -f "$REMOTE_CONFIG_FILE"
    fi
    launch "$udid" "$route" "$mock" "$log_actions" "$access" "$lang" "$analytics" "$scenario"
    local extras=""
    [[ -n "$route" ]] && extras+=", маршрут $route"
    [[ "$mock" == YES ]] && extras+=", моки"
    [[ "$scenario" != "-" ]] && extras+=", сценарий $scenario"
    [[ "$access" != "-" ]] && extras+=", доступ $access"
    [[ "$lang" != "-" ]] && extras+=", язык $lang"
    [[ ${#configs[@]} -gt 0 ]] && extras+=", remote config ${configs[*]}"
    [[ "$log_actions" == YES ]] && extras+=", лог действий"
    [[ "$analytics" == YES ]] && extras+=", аналитика в Firebase (DebugView)"
    echo "Запущено на $device (iOS $os, $udid)$extras."
    echo "stdout приложения: $APP_LOG"
}

launch() {
    local udid="$1" route="$2" mock="$3" log_actions="$4" access="${5:--}" lang="${6:--}" analytics="${7:-NO}"
    local scenario="${8:--}"
    local args=(-SpacelyMock "$mock" -SpacelyLogActions "$log_actions")
    [[ "$analytics" == YES ]] && args+=(-SpacelyAnalytics YES)
    [[ -n "$route" ]] && args+=(-SpacelyRoute "$route")
    [[ "$access" != "-" ]] && args+=(-SpacelyAccess "$access")
    [[ "$scenario" != "-" ]] && args+=(-SpacelyScenario "$scenario")
    # The argument domain takes precedence over the language chosen in the app settings.
    [[ "$lang" != "-" ]] && args+=(-AppleLanguages "($lang)")
    [[ -f "$REMOTE_CONFIG_FILE" ]] && args+=(-SpacelyRemoteConfig "$(cat "$REMOTE_CONFIG_FILE")")
    # Firebase uploads at once and shows the events in DebugView of the console. Last: the flag has no value, and the
    # argument domain would take the next argument for it.
    [[ "$analytics" == YES ]] && args+=(-FIRDebugEnabled)
    xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
    rm -f "$APP_LOG"
    local attempt
    for attempt in 1 2 3; do
        if xcrun simctl launch --stdout="$APP_LOG" --stderr="$APP_LOG" \
            "$udid" "$BUNDLE_ID" "${args[@]}" >/dev/null 2>"$LOGS/launch.err"; then
            return 0
        fi
        sleep 1
    done
    cat "$LOGS/launch.err" >&2
    die "не удалось запустить приложение"
}

cmd_stop() {
    xcrun simctl terminate "$(current_udid)" "$BUNDLE_ID" 2>/dev/null || true
}

cmd_open() {
    [[ $# -ge 1 ]] || die "укажите маршрут, например browser/videos"
    local route="${1#spacely://}" mock="NO" log_actions="NO" access="-" lang="-" analytics="NO" scenario="-"
    [[ -f "$LAUNCH_FILE" ]] && read -r mock log_actions access lang analytics scenario <"$LAUNCH_FILE"
    launch "$(current_udid)" "$route" "$mock" "$log_actions" "$access" "$lang" "$analytics" "$scenario"
    echo "Открыто: $route"
}

cmd_url() {
    [[ $# -ge 1 ]] || die "укажите ссылку, например spacely://browser/videos"
    local url="$1"
    [[ "$url" == *"://"* ]] || url="spacely://$url"
    xcrun simctl openurl "$(current_udid)" "$url"
    echo "Отправлено: $url (подтвердите диалог «Открыть в Spacely?» в симуляторе)"
}

notify() {
    xcrun simctl spawn "$(current_udid)" notifyutil -p "app.spacely.Spacely.debug.$1"
}

# The notification Simulator's Device → Shake posts; UIKit in the simulator turns it into a shake event.
cmd_shake() {
    xcrun simctl spawn "$(current_udid)" notifyutil -p com.apple.UIKit.SimulatorShake
    echo "Встряхнуто"
}

cmd_shot() {
    local name="${1:-$(date +%H%M%S)}"
    local path="$SHOTS/$name.png"
    sleep "${SPACELY_SHOT_DELAY:-1}"  # даём анимациям закончиться
    xcrun simctl io "$(current_udid)" screenshot --type=png "$path" >/dev/null 2>&1
    echo "$path"
}

cmd_state() {
    local before
    before=$(wc -l <"$APP_LOG" | tr -d ' ')
    notify state
    sleep 1
    tail -n +"$((before + 1))" "$APP_LOG"
}

cmd_log() {
    tail -n "${1:-50}" "$APP_LOG"
}

# Без запуска через sim.sh — загруженный симулятор. Юнит-тесты (процесс xctest) пишут в ту же подсистему —
# их записи отброшены; интеграционные тесты идут в процессе приложения и видны.
cmd_oslog() {
    local last="5m" category="" debug="NO" follow="NO" udid="booted"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -c) category="$2"; shift 2 ;;
            --last) last="$2"; shift 2 ;;
            --debug) debug="YES"; shift ;;
            -f|--follow) follow="YES"; shift ;;
            *) die "неизвестная опция $1" ;;
        esac
    done
    [[ -f "$STATE_FILE" ]] && udid="$(cat "$STATE_FILE")"
    local predicate="subsystem == \"$LOG_SUBSYSTEM\" AND process != \"xctest\""
    [[ -n "$category" ]] && predicate+=" AND category CONTAINS[c] \"$category\""
    if [[ "$follow" == YES ]]; then
        local level=info
        [[ "$debug" == YES ]] && level=debug
        # `log` в симуляторе пишет в stderr «getpwuid_r did not find a match for uid 501».
        exec xcrun simctl spawn "$udid" log stream --level "$level" --style compact --predicate "$predicate" \
            2> >(grep -v getpwuid_r >&2)
    fi
    local levels=(--info)
    [[ "$debug" == YES ]] && levels+=(--debug)
    xcrun simctl spawn "$udid" log show --last "$last" "${levels[@]}" --style compact --predicate "$predicate" \
        2> >(grep -v getpwuid_r >&2)
}

cmd_test() {
    local scheme="$SCHEME" os="$DEFAULT_OS"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -o) os="$2"; shift 2 ;;
            -*) die "неизвестная опция $1" ;;
            *) scheme="$1"; shift ;;
        esac
    done
    local udid run
    udid="$(resolve_udid "$DEFAULT_DEVICE" "$os")"
    run="$(test_artifact_dir test "$scheme" "$udid" "$DEFAULT_DEVICE" "$os")"
    echo "Артефакты: $run"
    generate "$run/generate.log"
    local log="$run/xcodebuild.log" result="$run/tests.xcresult" status=0
    echo "Тесты ($scheme, iOS $os)…"
    local skip=()
    # Интеграционные тесты требуют доступа к галерее и идут отдельной командой (UI-тесты — в своей схеме).
    [[ "$scheme" == "$SCHEME" ]] && skip=(-skip-testing:SpacelyIntegrationTests)
    xcodebuild test \
        -workspace "$ROOT/Spacely.xcworkspace" -scheme "$scheme" \
        -destination "platform=iOS Simulator,id=$udid" \
        -derivedDataPath "$DERIVED" -resultBundlePath "$result" \
        -skipMacroValidation -quiet ${skip[@]+"${skip[@]}"} >"$log" 2>&1 || status=$?
    echo "$status" >"$run/exit-status"
    summary "$result" "$run/summary.json"
    if [[ $status -ne 0 ]]; then
        report "$log"
        die "тесты не прошли, полный лог: $log"
    fi
}

cmd_uitest() {
    local device="$DEFAULT_DEVICE" os="$DEFAULT_OS" only="SpacelyUITests"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -d) device="$2"; shift 2 ;;
            -o) os="$2"; shift 2 ;;
            -*) die "неизвестная опция $1" ;;
            *) only="SpacelyUITests/${1#SpacelyUITests/}"; shift ;;
        esac
    done
    local udid
    udid="$(resolve_udid "$device" "$os")"
    run_uitest "$only" "$udid" "$device" "$os"
}

run_uitest() {
    local only="$1" udid="$2" device="$3" os="$4" scenario_file="${5:-}"
    local run
    run="$(test_artifact_dir uitest "$only" "$udid" "$device" "$os")"
    local log="$run/xcodebuild.log" result="$run/tests.xcresult" out="$run/screenshots" attachments="$run/attachments"
    mkdir -p "$out" "$attachments"
    local -a runner_env=() parallel=()
    if [[ -n "$scenario_file" ]]; then
        cp "$scenario_file" "$run/scenario.json"
        runner_env+=(TEST_RUNNER_SPACELY_UI_SCENARIO="$(cat "$run/scenario.json")")
    fi
    case "$only" in
        SpacelyUITests/ScenarioUITests*|SpacelyUITests/CompressionQueueUITests*|SpacelyUITests/PhotoLibraryUITests*)
            parallel=(-parallel-testing-enabled NO) ;;
    esac
    echo "Артефакты: $run"
    generate "$run/generate.log"
    echo "UI-тесты ($only) на $device, iOS ${os}…"
    local status=0
    env ${runner_env[@]+"${runner_env[@]}"} xcodebuild test \
        -workspace "$ROOT/Spacely.xcworkspace" -scheme "$UI_SCHEME" \
        -destination "platform=iOS Simulator,id=$udid" \
        -derivedDataPath "$DERIVED" -resultBundlePath "$result" \
        -skipMacroValidation -quiet -only-testing:"$only" ${parallel[@]+"${parallel[@]}"} >"$log" 2>&1 || status=$?
    echo "$status" >"$run/exit-status"
    xcrun xcresulttool export attachments --path "$result" --output-path "$attachments" \
        >"$run/attachments.log" 2>&1 || true
    if [[ -f "$attachments/manifest.json" ]]; then
        /usr/bin/python3 - "$attachments" "$out" <<'PY'
import json, re, shutil, sys
from pathlib import Path

attachments, out = map(Path, sys.argv[1:])
for test in json.loads((attachments / "manifest.json").read_text()):
    for attachment in test.get("attachments", []):
        source = attachments / attachment["exportedFileName"]
        if source.suffix.lower() != ".png" or not source.is_file():
            continue
        name = attachment.get("suggestedHumanReadableName") or source.name
        name = re.sub(r"_\d+_[0-9A-Fa-f-]{36}(?=\.\w+$)", "", name).replace("/", "_")
        target = out / name
        suffix = 2
        while target.exists():
            target = out / f"{Path(name).stem}-{suffix}{Path(name).suffix}"
            suffix += 1
        shutil.copyfile(source, target)
PY
    fi
    if [[ -d "$SHOTS/uitest" && ! -L "$SHOTS/uitest" ]]; then
        mv "$SHOTS/uitest" "$(mktemp -d "$BUILD_DIR/results/uitest/legacy.XXXXXX")/screenshots"
    fi
    ln -sfn "../results/uitest/${run##*/}/screenshots" "$SHOTS/uitest"
    ls "$out"/*.png 2>/dev/null || true
    summary "$result" "$run/summary.json"
    if [[ $status -ne 0 ]]; then
        report "$log"
        die "UI-тесты не прошли, полный лог: $log"
    fi
}

cmd_scenario() {
    local scenario_file="${1:-}" device="$DEFAULT_DEVICE" os="$DEFAULT_OS" udid
    [[ -f "$scenario_file" ]] || die "укажите файл сценария JSON"
    shift
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -d) device="$2"; shift 2 ;;
            -o) os="$2"; shift 2 ;;
            *) die "неизвестная опция $1" ;;
        esac
    done
    /usr/bin/python3 -m json.tool "$scenario_file" >/dev/null || die "некорректный JSON: $scenario_file"
    udid="$(resolve_udid "$device" "$os")"
    run_uitest SpacelyUITests/ScenarioUITests/testScenario "$udid" "$device" "$os" "$scenario_file"
}

cmd_queue_uitest() (
    local device="$DEFAULT_DEVICE" os="$DEFAULT_OS"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -d) device="$2"; shift 2 ;;
            -o) os="$2"; shift 2 ;;
            *) die "неизвестная опция $1" ;;
        esac
    done
    command -v ffmpeg >/dev/null || die "для генерации тестовых видео нужен ffmpeg"
    local model_udid runtime type udid="" staging
    model_udid="$(resolve_udid "$device" "$os")"
    runtime="com.apple.CoreSimulator.SimRuntime.iOS-${os//./-}"
    type="$(xcrun simctl list devices available -j | /usr/bin/python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"][sys.argv[1]]
print(next(d["deviceTypeIdentifier"] for d in devices if d["udid"] == sys.argv[2]))
' "$runtime" "$model_udid")"

    staging="$(mktemp -d "$SIM_DATA/queue-fixtures.XXXXXX")"
    cleanup_queue_uitest() {
        local status=$?
        rm -rf "$staging"
        if [[ -n "$udid" ]]; then
            xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
            if ! xcrun simctl delete "$udid"; then
                echo "Не удалось удалить временный симулятор $udid" >&2
                status=1
            fi
        fi
        exit "$status"
    }
    trap cleanup_queue_uitest EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    local index name="Spacely Queue Test ${staging##*.}"
    udid="$(xcrun simctl create "$name" "$type" "$runtime")"
    echo "Временный симулятор: $name ($udid)"
    xcrun simctl bootstatus "$udid" -b >/dev/null
    # Three distinct, high-bitrate sources keep a batch in flight long enough to terminate the app.
    for index in 1 2 3; do
        ffmpeg -hide_banner -loglevel error -f lavfi -i 'testsrc2=size=1920x1080:rate=30' \
            -t 12 -filter_threads 2 -vf "hue=h=$((index * 60))" \
            -c:v libx264 -threads 4 -preset ultrafast -crf 12 -pix_fmt yuv420p "$staging/queue-$index.mov"
    done
    xcrun simctl addmedia "$udid" "$staging/"*.mov
    run_uitest SpacelyUITests/PhotoLibraryUITests/testFullAccessScansLibrary "$udid" "$name" "$os"
    TEST_RUNNER_SPACELY_REQUIRE_QUEUE_FIXTURES=YES run_uitest \
        SpacelyUITests/CompressionQueueUITests/testInterruptedBatchResumesAfterRelaunch "$udid" "$name" "$os"
)

cmd_calibrate() {
    local os="$DEFAULT_OS" only=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -o) os="$2"; shift 2 ;;
            photo) only+=(-only-testing:PhotoCompressorTests/PhotoCalibrationTests); shift ;;
            video) only+=(-only-testing:VideoCompressorTests/VideoCalibrationTests); shift ;;
            *) die "неизвестный аргумент $1 (photo, video, -o iOS)" ;;
        esac
    done
    [[ ${#only[@]} -gt 0 ]] || only=(
        -only-testing:PhotoCompressorTests/PhotoCalibrationTests
        -only-testing:VideoCompressorTests/VideoCalibrationTests
    )
    local fixtures="$ROOT/Fixtures"
    [[ -d "$fixtures" && -n "$(ls -A "$fixtures" 2>/dev/null)" ]] \
        || die "положите тестовые медиа в Fixtures/ (4K60, 1080p, HDR, скринкаст, ProRAW, PNG, JPEG)"
    # Процессы симулятора не читают ~/Desktop (TCC) — работаем с копией.
    local copy="$SIM_DATA/Fixtures" out="$SIM_DATA/calibration" reports="$BUILD_DIR/calibration"
    rsync -a --delete "$fixtures/" "$copy/"
    rm -rf "$out" "$reports"
    mkdir -p "$out" "$reports"
    local udid
    udid="$(resolve_udid "$DEFAULT_DEVICE" "$os")"
    generate
    local log="$LOGS/calibrate.log"
    local result="$BUILD_DIR/results/calibrate.xcresult"
    rm -rf "$result"
    echo "Калибровка на $(find "$copy" -type f ! -name '.*' | wc -l | tr -d ' ') файлах (iOS $os)… это долго"
    # xcodebuild передаёт процессу тестов переменные TEST_RUNNER_* без префикса.
    if ! TEST_RUNNER_SPACELY_FIXTURES="$copy" TEST_RUNNER_SPACELY_CALIBRATION="$out" xcodebuild test \
        -workspace "$ROOT/Spacely.xcworkspace" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$udid" \
        -derivedDataPath "$DERIVED" -resultBundlePath "$result" \
        -skipMacroValidation -quiet "${only[@]}" >"$log" 2>&1; then
        report "$log"
        summary "$result"
        die "калибровка не прошла, полный лог: $log"
    fi
    cp "$out"/*.md "$reports"/ 2>/dev/null || die "отчёты не записаны, лог: $log"
    for file in "$reports"/*.md; do
        echo
        cat "$file"
    done
    echo
    echo "Отчёты: $reports"
}

cmd_devices() {
    xcrun simctl list devices available | grep -E "^--|iPhone|iPad"
}

cmd_ui() {
    xcrun simctl ui "$(current_udid)" "$@"
}

cmd_privacy() {
    [[ $# -ge 1 ]] || die "укажите grant, revoke или reset"
    xcrun simctl privacy "$(current_udid)" "$1" "${2:-photos}" "$BUNDLE_ID"
}

# `simctl privacy grant photos` пишет разрешение в TCC, но PhotoKit (iOS 17 и 26) его не видит:
# статус остаётся notDetermined. Поэтому доступ выдаётся как у пользователя — через диалог в UI-тесте.
cmd_allow_photos() {
    cmd_uitest PhotoLibraryUITests/testFullAccessScansLibrary "$@"
}

# Интеграционные тесты на настоящей галерее (SpacelyIntegrationTests, в процессе приложения):
# 1) доступ к галерее через allow-photos, 2) сами тесты, 3) LibraryDeletionUITests — пакетное удаление
# одним диалогом; он же удаляет файлы, созданные тестами (удаление без диалога невозможно).
cmd_integration() {
    local device="$DEFAULT_DEVICE" os="$DEFAULT_OS" only="SpacelyIntegrationTests"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -d) device="$2"; shift 2 ;;
            -o) os="$2"; shift 2 ;;
            -*) die "неизвестная опция $1" ;;
            *) only="SpacelyIntegrationTests/${1#SpacelyIntegrationTests/}"; shift ;;
        esac
    done
    cmd_allow_photos -d "$device" -o "$os"
    local udid run
    udid="$(resolve_udid "$device" "$os")"
    run="$(test_artifact_dir integration "$only" "$udid" "$device" "$os")"
    local log="$run/xcodebuild.log" result="$run/tests.xcresult"
    echo "Артефакты: $run"
    echo "Интеграционные тесты ($only) на $device, iOS ${os}…"
    local status=0
    xcodebuild test \
        -workspace "$ROOT/Spacely.xcworkspace" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$udid" \
        -derivedDataPath "$DERIVED" -resultBundlePath "$result" \
        -skipMacroValidation -quiet -only-testing:"$only" >"$log" 2>&1 || status=$?
    echo "$status" >"$run/exit-status"
    summary "$result" "$run/summary.json"
    [[ $status -ne 0 ]] && report "$log"
    # Чистим галерею даже после упавших тестов.
    cmd_uitest LibraryDeletionUITests/testBatchDeletionNeedsOneConfirmation -d "$device" -o "$os"
    [[ $status -eq 0 ]] || die "интеграционные тесты не прошли, полный лог: $log"
}

cmd_media() {
    [[ $# -ge 1 ]] || die "укажите файлы"
    # Процессы симулятора не читают ~/Desktop (TCC) — файлы импортируются из копии вне репозитория.
    local staging="$SIM_DATA/media"
    rm -rf "$staging" && mkdir -p "$staging"
    local files=() file
    for file in "$@"; do
        [[ -f "$file" ]] || die "нет файла: $file"
        cp "$file" "$staging/" && files+=("$staging/$(basename "$file")")
    done
    xcrun simctl addmedia "$(current_udid)" "${files[@]}"
    rm -rf "$staging"
}

command="${1:-help}"
shift || true
case "$command" in
    build) cmd_build "$@" ;;
    run) cmd_run "$@" ;;
    stop) cmd_stop ;;
    open) cmd_open "$@" ;;
    url) cmd_url "$@" ;;
    shot) cmd_shot "$@" ;;
    state) cmd_state ;;
    shake) cmd_shake ;;
    log) cmd_log "$@" ;;
    oslog) cmd_oslog "$@" ;;
    test) cmd_test "$@" ;;
    uitest) cmd_uitest "$@" ;;
    scenario) cmd_scenario "$@" ;;
    queue-uitest) cmd_queue_uitest "$@" ;;
    calibrate) cmd_calibrate "$@" ;;
    integration) cmd_integration "$@" ;;
    devices) cmd_devices ;;
    ui) cmd_ui "$@" ;;
    privacy) cmd_privacy "$@" ;;
    allow-photos) cmd_allow_photos "$@" ;;
    media) cmd_media "$@" ;;
    help | -h | --help) usage ;;
    *) usage; exit 1 ;;
esac
