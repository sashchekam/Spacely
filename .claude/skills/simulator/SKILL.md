---
name: simulator
description: Build, launch and drive the Spacely iOS app in the Simulator — open any screen by route, use mock data, take and view screenshots, dump TCA state, read logged actions, run UI scenario tests that tap through screens, switch iPhone/iPad and iOS 17/26. Use whenever asked to run the app, check how a screen looks, verify a UI change, reproduce a navigation bug, or test on iPad / iOS 17.
---

# Spacely в симуляторе

Всё делается через `scripts/sim.sh` из корня репозитория (`scripts/sim.sh help` — полный список).
Скрипт сам делает `tuist generate`, печатает только ошибки и хранит артефакты сборки вне репозитория
(процессы симулятора не имеют доступа к `~/Desktop`).

## Посмотреть экран

```bash
scripts/sim.sh run -r browser/videos --mock      # собрать, установить, открыть сразу нужный экран
scripts/sim.sh shot browser                       # → .build/screenshots/browser.png, открыть через Read
scripts/sim.sh open settings                      # другой экран (быстрый перезапуск без сборки)
scripts/sim.sh state                              # дамп AppFeature.State (customDump) из stdout приложения
```

- Маршруты — `AppRoute` в `Modules/Features/AppFeature/Sources/AppRoute.swift`:
  `overview`, `onboarding`, `browser/<категория>`, `compare/<категория>?item=<id>`, `settings`,
  `compress`, `compress/<категория>`, `progress`. Категории: `videos`, `large-videos`, `raw`, `screenshots`, `photos`.
- Маршрут полностью задаёт навигационное состояние, поэтому `open` — это перезапуск с `-SpacelyRoute`, а не deep link:
  `simctl openurl` в iOS 26 показывает системный диалог «Open in "Spacely"?», который нельзя подтвердить без UI-теста.
  Если диалог всё же появился и мешает — `xcrun simctl shutdown all`, затем `run` заново.
- `--mock` подставляет `previewValue` всех зависимостей (фейковые данные без PhotoKit).
- `--log-actions` печатает каждое действие и diff состояния (`_printChanges`) — читать через `scripts/sim.sh log 100`.
- Если нужного экрана нет в маршрутах — добавь маршрут (см. раздел ниже), это дешевле, чем кликать.

## Устройства и окружение

```bash
scripts/sim.sh run -d "iPad Pro 13-inch (M4)" -r browser/videos --mock     # iPad, iOS 26 (три колонки)
scripts/sim.sh run -o 17.0 -r overview                                     # минимальная iOS (сам возьмёт iPhone 15 Pro)
scripts/sim.sh ui appearance dark                                          # тёмная тема
scripts/sim.sh ui content_size accessibility-extra-extra-extra-large       # крупный Dynamic Type
scripts/sim.sh privacy grant photos                                        # доступ к галерее
scripts/sim.sh media ~/path/video.mov                                      # добавить медиа в галерею
scripts/sim.sh devices                                                     # список симуляторов
```

После смены устройства через `run` команды `open`, `shot`, `state` работают с ним.
Проверяй UI минимум на iPhone и iPad; поведение iOS 17 — на `-o 17.0` / `-o 17.2`.

## Нажимать кнопки: UI-сценарии

Тапов из shell нет — для взаимодействия пиши короткий XCUITest в `App/UITests/` и запускай:

```bash
scripts/sim.sh uitest NavigationUITests/testCompressionFlowFromOverview
# скриншоты шагов → .build/screenshots/uitest/<имя>.png
```

- Запуск на нужном экране: `XCUIApplication.spacely(route: "browser/videos")` (моки включены по умолчанию).
- Скриншот шага: `screenshot("02-setup", of: app)`.
- Элементы ищутся по `accessibilityIdentifier` в формате `<экран>.<элемент>` (`browser.compress`,
  `overview.category.videos`). Добавляй идентификаторы всем интерактивным элементам новых экранов.
- Временные сценарии для разовой проверки можно удалить после проверки; полезные — оставить как регрессионные.

## Добавить маршрут

1. Новый case в `AppRoute`, разбор в `init?(components:query:)` и обратный `url`.
2. Состояние для маршрута в `AppFeature.State.apply(_:)`.
3. Тест в `AppRouteTests.urlRoundTrips` и при необходимости в `AppFeatureTests`.
4. Таблица маршрутов в doc-комментарии `AppRoute` и в этом файле.

## Тесты

```bash
scripts/sim.sh test                 # все юнит-тесты (без UI-тестов)
scripts/sim.sh test AppFeature      # один модуль (схема = имя модуля)
scripts/sim.sh test -o 17.0         # на iOS 17
```

При падении скрипт печатает причины из `.xcresult`. Всё, что касается SwiftData, гоняй и на `-o 17.0`:
там свои баги (например, второй `ModelContainer` в процессе ломает сохранение в первый — тесты хранилища
работают на общем контейнере `TestContainer` и идут последовательно).
