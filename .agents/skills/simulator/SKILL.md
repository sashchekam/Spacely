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
scripts/sim.sh shot browser                       # → .build/screenshots/browser.png, посмотреть через view_image
scripts/sim.sh open settings                      # другой экран (быстрый перезапуск без сборки)
scripts/sim.sh state                              # дамп AppFeature.State (customDump) из stdout приложения
scripts/sim.sh shake                              # встряхнуть устройство — меню отладки поверх текущего экрана
scripts/sim.sh oslog --last 10m                   # логи приложения и виджета (unified log, Logger.<категория>)
```

- Маршруты — `AppRoute` в `Modules/Features/AppFeature/Sources/AppRoute.swift`:
  `overview`, `pick` (обзор + `PhotosPicker`), `onboarding`, `browser/<категория>`, `compare/<категория>?item=<id>`,
  `settings`, `compress`, `compress/<категория>`, `progress`, `debug` (меню отладки, только Debug),
  `debug/remote-config` (параметры remote config), `debug/remote-config?key=<имя>` (параметр и его переопределение), `debug/analytics` (журнал аналитики). Категории: `videos`, `large-videos`, `raw`, `screenshots`,
  `photos`. Быстрые действия на иконке — те же ссылки (`UIApplicationShortcutItems` в `Project.swift`).
- Сравнение: с `--mock` — `compare/videos?item=preview-video-1` (id моков — `preview-…`, `MediaItem.previewLibrary`);
  на настоящей галерее id берётся из `scripts/sim.sh state | grep 'id: "'` после `run -r browser/photos`.
  Кадры живого сравнения сжимаются в симуляторе программным HEVC — видео-фрагмент готов за несколько секунд.
- Маршрут полностью задаёт навигационное состояние, поэтому `open` — это перезапуск с `-SpacelyRoute`, а не deep link:
  `simctl openurl` в iOS 26 показывает системный диалог «Open in "Spacely"?», который нельзя подтвердить без UI-теста.
  Если диалог всё же появился и мешает — `xcrun simctl shutdown all`, затем `run` заново.
- `--mock` подставляет `previewValue` всех зависимостей (фейковые данные без PhotoKit).
- `--scenario empty-library|scanning|interrupted-queue` включает моки и открывает воспроизводимое состояние.
  `open` сохраняет сценарий. Для XCUITest — `XCUIApplication.spacely(scenario:)`.
- `--access limited|denied|notDetermined` (только с `--mock`) — другой доступ к галерее: баннер ограниченного
  доступа, заглушка «Нет доступа к фото», онбординг при первом запуске. `open` запоминает флаг.
- `--config имя=значение` (можно несколько) — переопределить параметр remote config на этот запуск
  (`-SpacelyRemoteConfig`, JSON): `--config demo_limit=3 --config 'demo_banner={"title":"Hi"}'`; `open` запоминает.
  Без `--mock` приложение обращается к Firebase, только если в `App/Resources` лежит `GoogleService-Info.plist`;
  с `--mock` Firebase не используется, переопределения из меню отладки живут до перезапуска.
- `--analytics` — Debug-сборка отправляет аналитику в Firebase (`-SpacelyAnalytics YES -FIRDebugEnabled`, события в
  DebugView консоли; нужен `GoogleService-Info.plist`, иначе только журнал); без флага события видны лишь в журнале
  меню отладки и в `scripts/sim.sh oslog -c analytics --debug`. `open` запоминает флаг.
- `--log-actions` печатает каждое действие и diff состояния (`_printChanges`) — читать через `scripts/sim.sh log 100`.
- Логи (`Logger.<категория>`: сканер, очередь, компрессор, запись, навигация, виджет) — в unified log, не в stdout:
  `scripts/sim.sh oslog [-c scanner|queue|nav…] [--last 30m] [--debug] [-f]`. Записи юнит-тестов (`xctest`)
  отброшены, процесс виджета виден. Вехи очереди и сканера — уровня `notice`, подробности по файлам — `info`.
- Язык интерфейса: без флага приложение на языке симулятора (сейчас английский) или на выбранном в его настройках;
  `--lang ru|en|es|de|fr|zh-Hans` перекрывает и то и другое (`-AppleLanguages`), `open` запоминает флаг. Выбор в
  настройках хранится в `AppleLanguages` приложения; сбросить:
  `xcrun simctl spawn booted defaults delete "$(xcrun simctl get_app_container booted app.spacely.Spacely data)/Library/Preferences/app.spacely.Spacely.plist" AppleLanguages`.
- Если нужного экрана нет в маршрутах — добавь маршрут (см. раздел ниже), это дешевле, чем кликать.

## Устройства и окружение

```bash
scripts/sim.sh run -d "iPad Pro 13-inch (M4)" -r browser/videos --mock     # iPad, iOS 26 (три колонки)
scripts/sim.sh run -o 17.0 -r overview                                     # минимальная iOS (сам возьмёт iPhone 15 Pro)
scripts/sim.sh ui appearance dark                                          # тёмная тема
scripts/sim.sh ui content_size accessibility-extra-extra-extra-large       # крупный Dynamic Type
scripts/sim.sh allow-photos                                                # полный доступ к галерее (см. ниже)
scripts/sim.sh media ~/path/video.mov                                      # добавить медиа в галерею
scripts/sim.sh devices                                                     # список симуляторов
```

После смены устройства через `run` команды `open`, `shot`, `state` работают с ним.

### Настоящая галерея (без `--mock`)

- `simctl privacy grant photos` на PhotoKit не действует: статус остаётся `notDetermined`. Доступ выдаёт
  `scripts/sim.sh allow-photos [-o 17.0]` — UI-тест проходит онбординг, нажимает «Allow Full Access» в системном
  диалоге и ждёт сумму на обзоре. Доступ сохраняется: дальше `run -r overview` без `--mock` сканирует галерею.
- Не оставляй системный диалог доступа висеть: если приложение перезапустить, пока он открыт, iOS 17 засчитает
  отказ. Сброс — `scripts/sim.sh privacy reset photos`.
- Лог сканера (длительность сканирования, применённые изменения): `scripts/sim.sh oslog -c scanner`.
- Изменения на лету: `scripts/sim.sh media <файл>` при открытом приложении → сумма на обзоре обновится.
- Кэш сканера — SwiftData в контейнере приложения:
  `sqlite3 "$(xcrun simctl get_app_container booted app.spacely.Spacely data)/Library/Application Support/Spacely.store" "select * from ZCACHEDASSET"`.
Проверяй UI минимум на iPhone и iPad; поведение iOS 17 — на `-o 17.0` / `-o 17.2`.

### Интеграционные тесты на галерее

```bash
scripts/sim.sh integration                         # iOS 26; -o 17.0 — iOS 17
scripts/sim.sh integration LibraryIntegrationTests/photoKeepsMetadataFromPhotos()
```

- Тесты `App/IntegrationTests` (Swift Testing) идут в процессе приложения (TEST_HOST) и видят его доступ к фото.
  Команда сама: 1) выдаёт доступ (`allow-photos`), 2) гоняет тесты, 3) запускает `LibraryDeletionUITests` — он
  открывает отладочный экран `-SpacelyDeletionCheck YES`, отклоняет и подтверждает системный диалог удаления и так
  удаляет всё, что тесты записали через `TestLibrary.register`.
- Скриншоты диалога удаления — `.build/screenshots/uitest/deletion-*.png`.
- Альбомы «Spacely Tests A/B» создаются один раз и остаются; скрытые тестовые фото удалить нельзя (PhotoKit их не
  отдаёт) — по одному копится в «Скрытых» симулятора.

## Нажимать кнопки: UI-сценарии

Для разовой проверки шаги можно передать в JSON. Базовый сценарий проверяет возобновление прерванного сжатия:

```bash
scripts/sim.sh scenario App/UITests/Scenarios/interrupted-queue.json
```

Обязательные поля — `route` и `steps`, опциональные — `scenario`, `language` (по умолчанию `ru`) и
`orientation` (`portrait`, `landscapeLeft` или `landscapeRight`). Для доступа к обзору в боковой панели iPad
задай `"orientation": "landscapeLeft"`.
Шаги `tap` и `waitFor` принимают `id`, `assertText` — `id` и `prefix`, `screenshot` — `name`.
Для взаимодействий, которые требуют XCTest API, пиши сценарий в `App/UITests/`:

```bash
scripts/sim.sh uitest NavigationUITests/testCompressionFlowFromOverview
# скриншоты шагов → .build/screenshots/uitest/<имя>.png
```

- Запуск на нужном экране: `XCUIApplication.spacely(route: "browser/videos")` (моки включены по умолчанию;
  `access: "limited"` — другой доступ к галерее).
- Скриншот шага: `screenshot("02-setup", of: app)`.
- Кнопка, которая включается после загрузки данных («Сжать» в списке и шторке): `app.waitUntilEnabled(button)`.
  Онбординг: `app.completeOnboarding()`.
- iPad в альбомной ориентации: `XCUIDevice.shared.orientation = .landscapeLeft` до `launch()` (пример —
  `IPadUITests`); скриншоты в альбомной ориентации XCUITest обрезает — смотри результат проверок, а не картинку.
  Если картинка всё же нужна: UI-тест поворачивает iPad, запускает приложение и держит экран (`Thread.sleep`), а
  снимок делает `xcrun simctl io <udid> screenshot` (он портретный — повернуть: `ffmpeg -vf transpose=2`).
- Для снимка незавершённого анализа галереи используй `run -r overview --scenario scanning`.
- Фейковая очередь сжимает файл ~1 с, каждый пятый — с ошибкой; оригиналы «удаляются» без диалога.
- Элементы ищутся по `accessibilityIdentifier` в формате `<экран>.<элемент>` (`browser.compress`,
  `overview.category.videos`). Добавляй идентификаторы всем интерактивным элементам новых экранов.
- Временные сценарии для разовой проверки можно удалить после проверки; полезные — оставить как регрессионные.
- `scripts/sim.sh queue-uitest` готовит три синтетических видео через `ffmpeg` и проверяет восстановление очереди
  с PhotoKit на временном симуляторе. По завершении удаляется только созданный симулятор.

### Виджеты на домашнем экране

`simctl` виджеты не добавляет — это делает `WidgetsUITests` через SpringBoard (галерея виджетов → «Spacely» →
средний размер), нажимает «Видео» и сумму, в конце убирает виджет. Его хелперы (`addMediumWidget`, `removeWidget`,
`enterEditMode` — долгое нажатие на пустое место в доке) годятся и для разовой проверки:

- Суммы в виджете — из снимка, который пишет обзор: `run --mock [--access denied|notDetermined]` → в виджете суммы
  моков, «Нет доступа к фото» или «Сколько места можно освободить?». Снимок лежит в
  `$(xcrun simctl get_app_container <udid> app.spacely.Spacely groups)` → `WidgetSnapshot.json`.
- `sim.sh shot` после `sim.sh stop` показывает страницу со значком приложения, а виджет добавляется на первую:
  снимай экран UI-тестом после двух нажатий «Домой».
- После переустановки приложения iOS оставляет работать старый процесс расширения, и виджет рисуется старым кодом:
  `pkill -f SpacelyWidgets.appex/SpacelyWidgets` и запуск приложения с другим снимком (например, другим `--access`).
- Подписи SpringBoard — на языке симулятора (сейчас английский): «Edit», «Add Widget», «Done», «Remove». Виджет — на
  языке, выбранном в приложении (из снимка), иначе тоже на языке симулятора.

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

При падении скрипт печатает причины из `.xcresult`. Каждый прогон `test`, `uitest`, `integration` и `scenario`
сохраняет артефакты по напечатанному пути в `.build/results/`, а `.build/screenshots/uitest` ведёт к снимкам
последнего UI-прогона. Всё, что касается SwiftData, гоняй и на `-o 17.0`:
там свои баги (например, второй `ModelContainer` в процессе ломает сохранение в первый — тесты хранилища
работают на общем контейнере `TestContainer` и идут последовательно).

## Компрессоры и калибровка

Тесты `PhotoCompressor` / `VideoCompressor` работают на синтетических медиа: `MediaFixtures` из `TestSupport`
генерирует фото (камера / скриншот, P3, ориентация, GPS) и видео (H.264 / HEVC, HDR HLG 10 бит, поворот, звук,
геометка) во временной папке. HEVC в симуляторе кодируется программно и медленно — скорость сжатия
меряй только на устройстве.

```bash
scripts/sim.sh calibrate            # все файлы из Fixtures/ всеми пресетами → .build/calibration/*.md
scripts/sim.sh calibrate photo      # только фото (быстро); video — только видео
```

`Fixtures/` (вне git) копируется в `~/Library/Developer/Xcode/DerivedData/Spacely-CLI/Fixtures` — из `~/Desktop`
симулятор читать не может; путь приходит в тесты через `SPACELY_FIXTURES`. Отчёт сравнивает прогноз сканера
с фактом и предлагает значения `CompressionTuning` — переноси их в `CompressionTuning.default` вручную.
