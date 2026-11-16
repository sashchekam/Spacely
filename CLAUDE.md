# Spacely

iOS / iPadOS-приложение для сжатия фото и видео в галерее. Продукт описан в
[спецификации](<Spacely — спецификация iOS-приложения для сжатия фото и видео.md>), этапы и решения — в [PLAN.md](PLAN.md).
Отмечай в PLAN.md выполненные пункты и обновляй его, когда меняется решение.

Язык общения, комментариев, документации и интерфейса — русский.

## Инструменты Claude

По ходу разработки не стесняйся настраивать Claude Code под проект: создавать и улучшать скилы
(`.claude/skills/`), команды, хуки, разрешения (`.claude/settings.json`), скрипты в `scripts/`,
подключать MCP-серверы и другие утилиты, если это ускоряет работу или делает проверки надёжнее.
Общее храни в репозитории, личное — в `.claude/settings.local.json` (вне git). Новую утилиту коротко
опиши в этом разделе. Перед установкой чего-либо в систему (brew и т. п.) спроси пользователя.

Что уже есть:

- скил **simulator** — сборка, запуск на нужном экране, скриншоты, дамп состояния, UI-сценарии, iPhone/iPad, iOS 17/26;
- скил **new-feature** — чек-лист нового TCA- или Core-модуля;
- `scripts/sim.sh` — всё про симулятор и тесты (`scripts/sim.sh help`);
- `scripts/sim.sh allow-photos` — полный доступ к настоящей галерее симулятора через системный диалог (UI-тест)
  и сквозная проверка сканера;
- `scripts/sim.sh integration [-o 17.0]` — интеграционные тесты на настоящей галерее (`App/IntegrationTests`, идут
  в процессе приложения): сам выдаёт доступ, после тестов UI-тест `LibraryDeletionUITests` удаляет созданные файлы
  одним системным диалогом (отладочный экран `-SpacelyDeletionCheck YES`);
- `scripts/sim.sh calibrate [photo|video]` — сжатие всех файлов из `Fixtures/` всеми пресетами, отчёт
  «прогноз сканера против факта» и предлагаемые `CompressionTuning` в `.build/calibration/`;
- `MediaFixtures` (`TestSupport`) — синтетические фото и видео для тестов компрессоров.

## Команды

```bash
tuist install                         # после изменения Tuist/Package.swift
tuist generate --no-open              # после изменения манифестов или добавления файлов (sim.sh делает сам)
scripts/sim.sh build                  # сборка + синхронизация каталогов строк
scripts/sim.sh test [Модуль] [-o 17.0]
scripts/sim.sh run -r browser/videos --mock && scripts/sim.sh shot
scripts/sim.sh uitest [Класс/метод]
scripts/sim.sh integration [Suite/тест] [-o 17.0]   # PhotoKit: загрузка оригинала, запись, удаление
tuist inspect dependencies --only implicit   # неявные импорты между модулями
swift format -i -r --parallel App Modules    # форматирование (.swift-format)
```

Сгенерированные `*.xcodeproj` / `*.xcworkspace` не правь руками — источник правды в манифестах Tuist.

## Архитектура

- **TCA 1.26** (The Composable Architecture), Tuist 4, Swift 6 со строгой конкурентностью, iOS 17+.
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
  Каталог `Resources/Localizable.xcstrings` модуля заполняет `scripts/sim.sh build`; plural-варианты добавляй в каталог.
- Тесты — Swift Testing; редьюсеры — через `TestStore`. UI-тесты — XCTest в `App/UITests`. Код, которому нужен
  настоящий PhotoKit, — в `App/IntegrationTests` (`scripts/sim.sh integration`); созданные ассеты регистрируй
  через `TestLibrary.register`, иначе они останутся в галерее симулятора.
- У интерактивных элементов — `accessibilityIdentifier("<экран>.<элемент>")`.
- Размеры — `.formatted(.byteCount(style: .file))`, прогноз всегда со знаком «≈».
- Расчёты — в `SpacelyCore` на `MediaItem`, без PhotoKit: правила спецификации — `CompressionRules`,
  калибруемые коэффициенты — `CompressionTuning.default`. Сравнивай с примером из спецификации тестом.
- `rawValue` перечислений и биты `MediaTraits`, помеченные «хранится в SwiftData / настройках», не меняй.
  Модели SwiftData меняются только новой версией схемы (`SchemaV2` + этап в `SpacelyMigrationPlan`).

## Подводные камни (уже проверено)

- Репозиторий в `~/Desktop`: процессы симулятора (xctest, launchd_sim) туда не пускает TCC. Поэтому `sim.sh`
  кладёт DerivedData и stdout приложения в `~/Library/Developer/Xcode/DerivedData/Spacely-CLI`, а `calibrate`
  копирует туда `Fixtures/` и передаёт путь тестам через `TEST_RUNNER_SPACELY_FIXTURES`.
- HEVC в симуляторе кодируется программно (×0,1–0,7 реального времени), H.264 — быстрее реального.
  Скорость сжатия, Dolby Vision и пространственный звук проверяются только на устройстве.
- `@Reducer` не компилируется с `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` («circular reference») —
  MainActor по умолчанию включён только в `DesignSystem` и `App`.
- `simctl openurl` в iOS 26 показывает системный диалог подтверждения — для навигации используй `sim.sh open`.
- Шаблон Info.plist Tuist ставит `UIRequiredDeviceCapabilities = armv7` — переопределено в `Project.swift`, иначе iOS 26 не запускает приложение.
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
- Логи Core-модулей (`os.Logger`, subsystem `Spacely`) идут в unified log, а не в stdout — см. скил simulator.
- SwiftData на iOS 17: два `ModelContainer` с одной схемой в процессе ломают сохранение в первый (ошибка 134020).
  В приложении контейнер один (`ModelContainer.spacely()`, создаётся в `AppDependencies`), тесты — на общем
  `TestContainer` из `TestSupport` внутри `@Suite(.serialized)`. Всё про SwiftData проверяй и на `scripts/sim.sh test … -o 17.0`.
