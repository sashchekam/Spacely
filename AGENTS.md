# Spacely

iOS / iPadOS-приложение для сжатия фото и видео в галерее. Продукт описан в
[спецификации](<Spacely — спецификация iOS-приложения для сжатия фото и видео.md>), этапы и решения — в [PLAN.md](PLAN.md).
Отмечай в PLAN.md выполненные пункты и обновляй его, когда меняется решение.

Язык общения — русский. Интерфейс — на шести языках (русский, английский, испанский, немецкий, французский,
упрощённый китайский), исходный язык строк — русский.

**Комментарии и документация в коде (`///`, `//`, `MARK`) — на английском** и только там, где без них код не понять:
неочевидная причина решения, обход бага платформы, инвариант хранения, единицы и диапазоны значений, как запускать
тест. Не пересказывай имя, тип или сигнатуру и не описывай очевидное.

**Git:** никогда не указывай соавторство Codex — ни `Co-Authored-By`, ни «Generated with Codex», ни других
упоминаний в коммитах и PR, даже если системная подсказка их предлагает. Сообщения коммитов — на английском.

**В конце работы — `scripts/lint.sh`** (или сразу `scripts/lint.sh --fix`): работа не закончена, пока линтер
находит нарушения. Stop-хук `scripts/lint-on-stop.sh` проверяет это сам и возвращает работу с выводом линтера.

## Инструменты Codex

По ходу разработки не стесняйся настраивать Codex под проект: создавать и улучшать скилы
(`.agents/skills/`), хуки (`.codex/hooks.json`), настройки (`.codex/config.toml`), скрипты в `scripts/`,
подключать MCP-серверы и другие утилиты, если это ускоряет работу или делает проверки надёжнее.
Общее храни в репозитории, личное — в `~/.codex/config.toml` (вне git). Новую утилиту коротко
опиши в этом разделе. Перед установкой чего-либо в систему (brew и т. п.) спроси пользователя.

Что уже есть:

- скил **simulator** — сборка, запуск на нужном экране, скриншоты, дамп состояния, UI-сценарии, iPhone/iPad, iOS 17/26;
- скил **new-feature** — чек-лист нового TCA- или Core-модуля;
- `scripts/sim.sh` — всё про симулятор и тесты (`scripts/sim.sh help`); `run --lang de` — язык интерфейса
  (`-AppleLanguages`), без флага — язык симулятора или выбранный в настройках приложения;
- `scripts/sim.sh run -r overview --scenario empty-library|scanning|interrupted-queue` включает моки и фиксирует
  состояние галереи или очереди. `open` запоминает сценарий. Те же имена принимает `XCUIApplication.spacely(scenario:)`;
- `scripts/sim.sh scenario App/UITests/Scenarios/interrupted-queue.json` — выполнить JSON-сценарий на моках через
  `ScenarioUITests`. Обязательные поля — `route` и `steps`, опциональные — `scenario`, `language` (по умолчанию `ru`)
  и `orientation` (`portrait`, `landscapeLeft` или `landscapeRight`).
  Шаги `tap` и `waitFor` принимают `id`, `assertText` — `id` и `prefix`, `screenshot` — `name`;
- `test`, `uitest`, `integration` и `scenario` сохраняют каждый прогон по напечатанному пути в `.build/results/`:
  лог, параметры, код выхода, сводку JSON и `.xcresult` при наличии. `.build/screenshots/uitest` ведёт к снимкам
  последнего UI-прогона;
- `scripts/sim.sh run --config demo_limit=3` — переопределить параметр remote config на этот запуск
  (`-SpacelyRemoteConfig '{"demo_limit": 3}'`, в UI-тестах — `XCUIApplication.spacely(remoteConfig:)`); `open`
  перезапускает с теми же; параметры и переопределения в меню отладки — маршрут `debug/remote-config[?key=<имя>]`,
  сценарий — `RemoteConfigUITests`;
- `scripts/sim.sh run --analytics` — Debug-сборка отправляет аналитику в Firebase (`-SpacelyAnalytics YES
  -FIRDebugEnabled`, события видны в DebugView консоли; нужен `GoogleService-Info.plist`), без флага события попадают
  только в журнал меню отладки (маршрут `debug/analytics`, «Отправить тестовое событие») и в `oslog -c analytics --debug`;
  сценарий — `AnalyticsUITests`;
- `scripts/sim.sh oslog [-c категория] [--last 10m] [--debug] [-f]` — unified log приложения и виджета
  (`Logger.<категория>`), без записей юнит-тестов; `-c queue` — часть имени категории, `-f` — в реальном времени.
  stdout приложения (`scripts/sim.sh log`) — только дамп `state` и `--log-actions`;
- `python3 scripts/analytics-catalog.py` обновляет [справочник событий](docs/analytics/README.md) из `docs/analytics/events.json`; актуальность справочника проверяет линтер, контракт фабрик — `AnalyticsCatalogTests.swift`.
- `scripts/xcstrings.py` — уход за каталогами строк, его вызывает `scripts/sim.sh build` после `xcstringstool sync`:
  `fill-source` даёт каждому ключу явное русское значение, `check` печатает строки без перевода на какой-либо язык;
- `scripts/lint.sh [--fix] [--all | файл…]` — линтер: SwiftLint с правилами проекта из `.swiftlint.yml`, по умолчанию
  проверяет Swift-файлы, изменённые относительно HEAD, и новые. `--fix` сначала форматирует (swift-format) и чинит
  правила-регулярки, которые SwiftLint сам не исправляет (`scripts/lint-autofix.py` по JSON-отчёту). Новое
  правило — в `.swiftlint.yml`; если его можно исправить механически — научи `lint-autofix.py`;
- Stop-хук `scripts/lint-on-stop.sh` (`.codex/hooks.json`) — не даёт закончить работу, пока
  `scripts/lint.sh` находит нарушения; если сам линтер не запускается — после второй попытки только предупреждает;
- `scripts/sim.sh allow-photos` — полный доступ к настоящей галерее симулятора через системный диалог (UI-тест)
  и сквозная проверка сканера;
- `scripts/sim.sh integration [-o 17.0]` — интеграционные тесты на настоящей галерее (`App/IntegrationTests`, идут
  в процессе приложения): сам выдаёт доступ, после тестов UI-тест `LibraryDeletionUITests` удаляет созданные файлы
  одним системным диалогом (отладочный экран `-SpacelyDeletionCheck YES`);
- `scripts/sim.sh queue-uitest` — очередь на настоящей галерее: сжатие видео, приложение
  завершается посреди пачки, баннер «Сжатие прервано» → «Продолжить» → удаление оригиналов одним диалогом
  (нужен `ffmpeg`; команда создаёт временный симулятор, импортирует три синтетических видео, выдаёт доступ
  и удаляет только созданный симулятор). Для уже подготовленной галереи — `scripts/sim.sh uitest CompressionQueueUITests`;
- `scripts/sim.sh run --mock --access limited|denied|notDetermined` — моки с другим доступом к галерее: баннер
  ограниченного доступа, заглушка отказа, онбординг при первом запуске (`-SpacelyAccess`);
- UI-тесты — в своей схеме `SpacelyUITests` (без языка тестов, см. подводные камни); `LanguageUITests` выбирает в
  настройках немецкий, проверяет, что приложение закрылось и открылось на немецком, и возвращает язык системы;
- UI-сценарии на моках: `NavigationUITests` (основной сценарий целиком, онбординг, доступ, настройки → сумма,
  лимит 10 файлов в списке),
  `IPadUITests` (альбомная ориентация, шторка в правой колонке; запуск с `-d "iPad Pro 13-inch (M4)"`),
  `ComparisonUITests` (контекстное меню списка → сравнение → разделитель → зум);
  `BrowserGridUITests` (меню «•••» → «Колонки» → 4 и 5 колонок, iPhone и iPad; пункты меню «•••» ищутся по
  названию — идентификаторы туда не доходят);
- быстрые действия на иконке (`UIApplicationShortcutItems` в `Project.swift`, тип — ссылка `AppRoute`, обработка —
  `App/Sources/QuickActions.swift`): `QuickActionsUITests` жмёт иконку в SpringBoard — запуск с иконки (без аргументов,
  то есть настоящая галерея: сам проходит онбординг и выдаёт доступ) и действие в работающем приложении. Тест нажимает
  «Домой» — не гоняй параллельно другие UI-тесты на том же симуляторе;
- виджеты домашнего экрана (расширение `SpacelyWidgets` в `App/Widgets`, снимок сумм — модуль `WidgetData` через App
  Group): `WidgetsUITests` добавляет средний виджет через галерею SpringBoard, жмёт «Видео» и сумму, в конце убирает
  виджет; `run --mock [--access …]` пишет снимок моков, и виджет на симуляторе показывает их (см. скил simulator);
- сравнение на настоящей галерее: `scripts/sim.sh run -r browser/photos`, `scripts/sim.sh state | grep 'id: "'` —
  `localIdentifier`, затем `scripts/sim.sh open "compare/photos?item=<id>"`;
- `scripts/sim.sh calibrate [photo|video]` — сжатие всех файлов из `Fixtures/` всеми пресетами, отчёт
  «прогноз сканера против факта» и предлагаемые `CompressionTuning` в `.build/calibration/`;
- меню отладки (`DebugMenuFeature`, только Debug): встряска — `scripts/sim.sh shake` (в UI-тесте — Darwin-уведомление
  `com.apple.UIKit.SimulatorShake`, см. `DebugMenuUITests`) или маршрут `debug`; коммит, ветку и дату сборки пишет
  `scripts/build-stamp.sh` в `BuildStamp.plist` бандла (фаза «Build stamp» таргета `Spacely`), читает `BuildInfoClient`;
- `scripts/app-icon.sh` — иконка приложения: SVG из макета → три PNG 1024 (светлая, тёмная, тонированная, без
  альфа-канала) в `AppIcon.appiconset` и знак экрана запуска `LaunchMark` (132 pt, @2x/@3x, прозрачный);
  геометрия и цвета — в самом скрипте (та же геометрия — `SpacelyMark` в SwiftUI), нужен `rsvg-convert` (librsvg);
- сплэш при обычном запуске (без `-SpacelyRoute`): `LaunchSplash` в `DesignSystem`, решение «обзор или онбординг» —
  `AppFeature.State.splash`; разобрать анимацию по кадрам — `xcrun simctl io booted recordVideo` во время запуска,
  затем `ffmpeg -vf "fps=20,tile=…"` (при двух загруженных симуляторах `booted` берёт любой — лишний выключи);
- `MediaFixtures` (`TestSupport`) — синтетические фото и видео для тестов компрессоров; `livePhotoIdentifier` у обоих —
  пара Live Photo (`TestLibrary.createAsset(…, pairedVideo:)` в интеграционных тестах делает из неё настоящий Live Photo);
- фейки очереди (`Modules/Core/CompressionQueue/Tests/QueueFakes.swift`): галерея, компрессор и запись с поведением
  по файлу (iCloud, ошибка, «шлагбаум»), `FakeActivity` (фон), `FakeThermal` (перегрев), ожидание `queue.state(where:)`.

## Команды

```bash
tuist install                         # после изменения Tuist/Package.swift
tuist generate --no-open              # после изменения манифестов или добавления файлов (sim.sh делает сам)
scripts/sim.sh build                  # сборка + синхронизация каталогов строк
scripts/sim.sh test [Модуль] [-o 17.0]
scripts/sim.sh run -r browser/videos --mock && scripts/sim.sh shot
scripts/sim.sh uitest [Класс/метод]
scripts/sim.sh integration [Suite/тест] [-o 17.0]   # PhotoKit: загрузка оригинала, запись, удаление
scripts/sim.sh oslog [-c queue] [--last 10m] [-f]  # логи приложения (unified log)
tuist inspect dependencies --only implicit   # неявные импорты между модулями
scripts/lint.sh [--all]               # линтер: изменённые файлы или весь проект
scripts/lint.sh --fix [--all]         # форматирование (swift-format) + автоисправление, затем проверка
```

`swift format -i` напрямую не запускай — он схлопывает `{ }` в `{}`; форматируй через `scripts/lint.sh --fix`.

Сгенерированные `*.xcodeproj` / `*.xcworkspace` не правь руками — источник правды в манифестах Tuist.

## Архитектура

- **TCA 1.26** (The Composable Architecture), Tuist 4, Swift 6 со строгой конкурентностью, iOS 17+.
  TCA подключена с трейтом `ComposableArchitecture2Deprecations`: компилятор предупреждает об API, которого не будет
  в 2.0 — такие предупреждения исправляй сразу (замены — в скиле new-feature, «Правила TCA в проекте»).
- Модули описаны в одном месте — `Tuist/ProjectDescriptionHelpers/Module.swift`; все `.staticFramework`.
  - `Modules/Core/*` — логика без UI. `SpacelyCore` — доменные типы и клиенты зависимостей (интерфейсы).
  - `Modules/UI/DesignSystem` — общие SwiftUI-компоненты.
  - `Modules/Features/*` — экраны: редьюсер + View. Фичи друг о друге не знают.
  - `Modules/Features/AppFeature` — корневой редьюсер: навигация, маршруты, deep links.
  - `App/` — только `@main`, аргументы запуска и composition root (`AppDependencies`).
- Навигация: одно состояние (`path: StackState`, `destination`) рисуется `NavigationStack` в compact width
  и `NavigationSplitView` в regular. Фичи сообщают о намерениях через `delegate`-действия.
- Зависимости: клиенты (`@DependencyClient`) объявлены в `SpacelyCore` с `testValue`/`previewValue`;
  живые реализации — в Core-модулях, подключаются в `App/Sources/AppDependencies.swift`.
  `-SpacelyMock YES` включает `previewValue` для всех клиентов.
- Маршруты (`AppRoute`) полностью задают навигационное состояние: любой экран открывается при запуске
  (`-SpacelyRoute browser/videos`) или ссылкой `spacely://browser/videos`. Новый экран — новый маршрут.

## Соглашения

- Строки пишутся по-русски прямо в коде: `Text("…", bundle: .module)`, `LocalizedStringResource("…", bundle: .module)`.
  Каталог `Resources/Localizable.xcstrings` модуля заполняет `scripts/sim.sh build`; переводы на пять языков и
  plural-варианты добавляй в каталог — `build` печатает строки без перевода. Тексты `Info.plist` (запрос доступа к фото,
  быстрые действия) — в `App/Resources/InfoPlist.xcstrings`, в том числе русский.
- Одинаковое по-русски слово с разными формами в других языках («Видео» — категория и тип одного файла) — разные
  ключи: `String(localized: "media.kind.video", defaultValue: "Видео", bundle: .module)`.
- Настройки пользователя — `@Shared(.userSettings)` (`UserSettings` в `SpacelyCore`), а не свои клиенты или `UserDefaults`.
  Исключение — язык: это `AppleLanguages` приложения, `LanguageClient` (см. PLAN.md).
- Тесты — Swift Testing; редьюсеры — через `TestStore`. UI-тесты — XCTest в `App/UITests`. Код, которому нужен
  настоящий PhotoKit, — в `App/IntegrationTests` (`scripts/sim.sh integration`); созданные ассеты регистрируй
  через `TestLibrary.register`, иначе они останутся в галерее симулятора.
- У интерактивных элементов — `accessibilityIdentifier("<экран>.<элемент>")`.
- Стиль, который проверяет линтер: пустые фигурные скобки — с пробелом (`init() { }`, `Button("…") { }`);
  обёртка свойства и любой другой атрибут свойства (`@State`, `@Dependency`, `@Attribute(.unique)`, `@MainActor`) —
  на строке над `var`/`let`. Атрибуты функций и типов (`@Test func`, `@Model final class`) правило не трогает.
- Размеры — `.formatted(.byteCount(style: .file))`, прогноз всегда со знаком «≈».
- Remote config (Firebase) — параметр объявляется свойством `RemoteConfigKeys` (`SpacelyCore`): имя в консоли и
  значение по умолчанию; тип — `Bool`, `String`, `Int`, `Double` или `Codable` через `RemoteConfigCodable` (отсутствующее
  поле — `decodeIfPresent` со значением по умолчанию). Читается в фиче `@SharedReader(.remoteConfig(\.имя))`, в
  эффекте — `remoteConfig.snapshot()[\.имя]`, Core-модулю значение передаётся через `init`. Меню отладки показывает
  параметр само. Смысл имени не меняется: значение несовместимой формы — новое имя (`…_v2`).
- Аналитика (Firebase Analytics) — событие объявляется статической фабрикой в `SpacelyCore`
  (`Analytics/AnalyticsEvent+<область>.swift`, `init` внутренний), параметры — из общего словаря
  `AnalyticsParameter+Vocabulary.swift` (новое имя — туда же, с единицами в комментарии), значения — перечисления
  по `rawValue`, числа, `Duration`. Фича пишет `analytics.log(.событие(…))` из эффекта, когда факт состоялся; Core-модуль
  получает `AnalyticsClient` через `init`; экраны и источник перехода — `AppFeature`. Никаких идентификаторов ассетов,
  имён файлов, дат и мест съёмки, свободного текста; ошибка — `error.analyticsSummary`. Проверка событий в тесте —
  `AnalyticsRecorder` (`TestSupport`): `testValue` клиента молча ничего не делает. Firebase импортирует только
  `FirebaseServices` (правило линтера `firebase_outside_services`).
- Логи — `Logger.<категория>` из `SpacelyCore` (`Logging/Logger+Spacely.swift`); новая категория — там же, `print`
  и свой `Logger(subsystem:)` запрещает линтер. Уровни: `notice` — вехи (пачка началась, закончилась, пауза, итог
  сканирования), только он и выше сохраняются на диск; `info` / `debug` — подробности; `error` — сбой, после которого
  работа продолжается; `fault` — чего быть не должно. Строки без пометки — `<private>`: числа, кодеки, причины —
  `.public`, идентификаторы ассетов и имена файлов — `.private(mask: .hash)`, ошибки —
  `\(error.logSummary, privacy: .public)` (описания системных ошибок содержат пути). Сообщения — на английском,
  числа без форматирования по локали: байты, секунды (`\(elapsed / .seconds(1), format: .fixed(precision: 1)) s`).
- Расчёты — в `SpacelyCore` на `MediaItem`, без PhotoKit: правила спецификации — `CompressionRules`,
  калибруемые коэффициенты — `CompressionTuning.default`. Сравнивай с примером из спецификации тестом.
- `rawValue` перечислений и биты `MediaTraits`, помеченные «stored in SwiftData / user settings; don't change», не меняй.
  Модели SwiftData меняются только новой версией схемы (`SchemaV2` + этап в `SpacelyMigrationPlan`).

## Подводные камни (уже проверено)

- Репозиторий в `~/Desktop`: процессы симулятора (xctest, launchd_sim) туда не пускает TCC. Поэтому `sim.sh`
  кладёт DerivedData и stdout приложения в `~/Library/Developer/Xcode/DerivedData/Spacely-CLI`, а `calibrate`
  копирует туда `Fixtures/` и передаёт путь тестам через `TEST_RUNNER_SPACELY_FIXTURES`.
- HEVC в симуляторе кодируется программно (×0,1–0,7 реального времени), H.264 — быстрее реального.
  Скорость сжатия, Dolby Vision и пространственный звук проверяются только на устройстве.
- `AVAssetWriter` с несколькими дорожками держит одну неготовой, пока не получит данные в другую (чередование).
  Цикл, который сам выбирает дорожку по `isReadyForMoreMediaData`, зависает (на двух дорожках — на iOS 17, на трёх —
  через раз). Подавай каждую дорожку через `requestMediaDataWhenReady` на одной очереди (`Transcoder`, `FixtureFeeder`).
- `AVAssetTrack` держит свой `AVAsset` слабо: дорожка временного `AVURLAsset(url:)` в `insertTimeRange` даёт ошибку
  -12780. Держи ассет в переменной, пока работаешь с дорожкой.
- У композиции замедленного видео `nominalFrameRate` — средняя по растянутым участкам (120 кадр/с, замедленные
  вчетверо, — 48): ограничение частоты кадров считается по файлу (`VideoCompressor.compress(asset:metadataSource:)`).
- `@Reducer` не компилируется с `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` («circular reference») —
  MainActor по умолчанию включён только в `DesignSystem` и `App`.
- `simctl openurl` в iOS 26 показывает системный диалог подтверждения — для навигации используй `sim.sh open`.
  Неотвеченный диалог остаётся висеть поверх всего и после перезапуска приложения — убирает его перезагрузка
  симулятора (`xcrun simctl shutdown <udid> && xcrun simctl boot <udid>`).
- Меню отладки — отдельное `@Presents debugMenu`, а не `Destination`: поверх открытой шторки его показывает сама
  шторка (у корня уже есть модальное окно), иначе — тот же `.sheet` корня, что и `destination` (`AppView.rootSheet`).
  Встряску ловит расширение `UIWindow` в `App`: окно создаёт SwiftUI, своего подкласса не подставить.
- iOS 26: пока открыто меню быстрых действий SpringBoard (Liquid Glass), XCTest перед каждым действием ждёт его
  затихания 60 с — открывай меню в тестах как можно реже; пункт меню находится по названию, а его `identifier` —
  тип действия (ссылка `AppRoute`).
- `completion` у `withAnimation` ждёт все анимации транзакции, в том числе у экранов вне окна (корень
  `NavigationStack` под открытым списком) — их анимация не идёт, и `completion` не вызывается никогда. Конец перехода,
  от которого зависит состояние, отсчитывай по времени (`LaunchSplash.dissolve`).
- Шаблон Info.plist Tuist ставит `UIRequiredDeviceCapabilities = armv7` — переопределено в `Project.swift`, иначе iOS 26 не запускает приложение.
- Entitlements — файлом в репозитории (`App/AppGroup.entitlements`), не `.dictionary`: сгенерированный файл Tuist
  переписывает при каждом `tuist generate`, и идущая в это время сборка падает («Entitlements file … was modified
  during the build»), а в `.appex` не остаётся бинарника.
- Виджет: после переустановки iOS не перезапускает процесс расширения — виджет рисуется старым кодом
  (`pkill -f SpacelyWidgets.appex/SpacelyWidgets`). В виджете `.tint` и `Color.accentColor` не берут
  `NSAccentColorName` — фирменный цвет задаётся явно (`Color.brand`).
- `simctl privacy grant photos` на PhotoKit не действует (статус остаётся `notDetermined`) — доступ выдаёт
  `scripts/sim.sh allow-photos`. Системный диалог доступа не оставляй открытым: при перезапуске приложения iOS 17
  засчитает отказ (сброс — `scripts/sim.sh privacy reset photos`).
- Юнит-тесты модулей идут в отдельном процессе без доступа к галерее — PhotoKit проверяется только в
  `SpacelyIntegrationTests` (TEST_HOST = приложение). Удаление ассетов всегда показывает системный диалог: в
  hosted-тесте он повесит `performChanges` — удаление проверяется UI-тестом.
- Скрытые ассеты PhotoKit не отдаёт вовсе (альбом «Скрытые» заблокирован по умолчанию; iOS 17 и 26), даже с
  `includeHiddenAssets` — созданный скрытым ассет больше не найти по `localIdentifier`.
- В таргетах с MainActor по умолчанию (`App`, `DesignSystem`) замыкание `performChanges` наследует MainActor,
  а PhotoKit вызывает его на своей очереди — падение `dispatch_assert_queue`. Такой код — в `nonisolated`-функциях.
- Логи (`Logger.<категория>`, subsystem `Spacely`) идут в unified log, а не в stdout — `scripts/sim.sh oslog`.
  Юнит-тесты пишут в ту же подсистему из процесса `xctest` — `oslog` их отбрасывает. Длинное сообщение unified log
  обрезает, поэтому дамп состояния печатается в stdout (`// swiftlint:disable:next no_print`).
- `HistoryStore` — один экземпляр на процесс (`AppDependencies`): очередь пишет в него, сканер слушает его `changes()`
  и помечает результаты «Уже сжато». Сканер с отдельным экземпляром не узнает о новых файлах до изменения галереи.
- Очередь (`CompressionQueue`) публикует прогресс не чаще раза в 100 мс; в тестах — `publishInterval` поменьше.
  Состояние в тестах ждут через `queue.state(where:)`, а не `sleep`.
- `.accessibilityIdentifier` на контейнере перекрывает идентификаторы всех элементов внутри — ставь его на сами
  кнопки и тексты. Элемент с `.accessibilityElement(children: .ignore)` для XCUITest не `StaticText` — если тест
  ищет его в `staticTexts`, добавь трейт `.isStaticText` (так сделано у кольца прогресса `compressionRun.status`).
- `@Shared` сообщает подписчикам `publisher` до записи нового значения: в действии передавай значение из
  уведомления, а не читай `state.settings` (см. `settingsChanged` в обзоре и списке).
- `skipInFlightEffects()` у исчерпывающего `TestStore` записывает отменённые эффекты как ожидаемую ошибку — тест
  в отчёте «Expected Failure», а не «Passed». Перед ним ставь `store.exhaustivity = .off`.
- Тесты, которые меняют `@Shared`-настройки, создают состояние внутри
  `withDependencies { $0.defaultFileStorage = .inMemory }` — иначе изменение увидят параллельные тесты.
- Plural-варианты («1 файл / 3 файла / 12 файлов») — в каталоге модуля, где строка объявлена (общие подписи —
  `MediaPhrases` в `SpacelyCore`). `xcstringstool sync` их сохраняет. Если после правки каталога plural не
  применился — пересобери: однажды приложение скопировало бандл модуля до компиляции каталога.
- `if/else` с `.transition` внутри `VStack` или под общими модификаторами (`.card()`): на время перехода обе
  версии стоят одна под другой, и карточка подпрыгивает. Оборачивай их в `ZStack` (`summaryCard` обзора,
  `CategoryCard`); чтобы версии не смешивались, есть `.loadedContentOut` / `.loadedContentIn`.
- Две модальные шторки, которые меняются одним обновлением состояния (настройки → прогресс), показываются одним
  `.sheet` в `AppView` по `destination`.
- Онбординг — слой `ZStack` в `AppView`, а не `fullScreenCover`: модальное окно UIKit всегда выше остального, и
  сплэш, уходящий в иллюстрацию онбординга, оказался бы под ним.
- `.global` SwiftUI на iOS 17 внутри `TabView(.page)` отсчитывается от страницы, а не от окна (иллюстрация онбординга
  «выше» на ≈ 50 pt); координаты окна для сплэша меряет UIKit-щуп `WindowFrameProbe` (`convert(_:to: nil)`).
- Миграции SwiftData — только лёгкие: удаление записей в `didMigrate` кастомного этапа на iOS 17 не срабатывает.
  Кэш сканера при изменении формата сбрасывает сам сканер — подними `ChangeTokenStorage.cacheFormatVersion`.
  Миграцию проверяй на хранилище предыдущей версии (собрать его можно скриптом на macOS с копией старой схемы
  и подложить в контейнер приложения: `xcrun simctl get_app_container <udid> app.spacely.Spacely data`).
- SwiftData на iOS 17: два `ModelContainer` с одной схемой в процессе ломают сохранение в первый (ошибка 134020).
  В приложении контейнер один (`ModelContainer.spacely()`, создаётся в `AppDependencies`), тесты — на общем
  `TestContainer` из `TestSupport` внутри `@Suite(.serialized)`. Всё про SwiftData проверяй и на `scripts/sim.sh test … -o 17.0`.
- Компилятор каталогов выдаёт язык только для значений в состоянии `translated`. У исходного русского значений
  обычно нет, и без `xcstrings.py fill-source` в бандле модуля нет `ru.lproj` — русским пользователям iOS показывает
  запасной английский.
- `String(localized: LocalizedStringResource)` берёт язык из `resource.locale` (по умолчанию `Locale.current`), а не
  из локализации бандла. В тестовом раннере без приложения `Locale.current` английский даже с `-AppleLanguages (ru)` —
  поэтому у тестов в схеме ещё и регион RU. В приложении язык `Locale.current` совпадает с локализацией главного бандла
  (у него те же шесть `.lproj`). В виджете названиям категорий `locale` окружения задаётся явно.
- Язык тестов из схемы Xcode передаёт и приложению в UI-тестах, а аргумент перекрывает выбор в настройках — UI-тесты
  в отдельной схеме без языка. Без `-AppleLanguages` (`XCUIApplication.spacely(language: nil)`, запуск из SpringBoard,
  виджет) приложение на языке симулятора — такие тесты принимают подписи и на английском, и на русском.
- `Locale.preferredLanguages` уже содержит выбор приложения. Системный список — `CFPreferencesCopyAppValue("AppleLanguages",
  kCFPreferencesAnyApplication)`: `UserDefaults` глобальный домен в песочнице не читает (`persistentDomain` — `nil`).
- Firebase в статических фреймворках регистрирует компоненты в `+load`: без `-ObjC` у таргета приложения линкер их
  выбрасывает, `RemoteConfig.remoteConfig()` возвращает `nil`, и `await` его методов не завершается никогда.
  `FirebaseApp.app()` и `allApps` до `configure()` пишут в лог ошибку `I-COR000003`/`I-COR000005` — результат
  `configure()` запоминается в `FirebaseSetup` (`FirebaseServices`); вызывается он в `SpacelyApp.init`, до конца запуска.
  С Analytics фиктивный `GoogleService-Info.plist` должен иметь ключ API ровно из 39 символов: иначе Firebase
  Installations бросает исключение прямо в `configure()`.
  Без `GoogleService-Info.plist` `configure()` падает — его не вызывают. Firebase 13 требует Xcode 26.2.
- `NSError` из Objective-C внутри `extension Error` приходит с `Self == any Error`, и `type(of: self)` там тоже протокол:
  динамический тип — только `type(of: self as Any)` (так делает `Error.logSummary`).
- Убранный из `App/Resources` файл остаётся в собранном `Spacely.app` до чистой сборки (инкрементальная его не удаляет):
  проверяя «без `GoogleService-Info.plist`», удали его и из `DerivedData`.
- Расширение виджета не видит `AppleLanguages` приложения (свой домен настроек): выбор языка приходит в записи снимка,
  виджет ставит `.environment(\.locale, …)` и форматирует суммы через `Text("\(x, format: …)")`, а не `.formatted()`.
