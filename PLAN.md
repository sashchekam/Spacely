# Spacely — план разработки iOS-приложения

Основа — [спецификация](<Spacely — спецификация iOS-приложения для сжатия фото и видео.md>) и [макеты](https://claude.ai/artifact/C1eEggQ9KaNrgsQ4KXYkGG#page-dcb81aee8d83).
Стек: SwiftUI + The Composable Architecture, iOS / iPadOS 17+, Tuist для многомодульности. Единственная сторонняя зависимость — TCA (вместе с пакетами Point-Free, которые она тянет).

## Окружение

| Инструмент | Версия |
| --- | --- |
| Xcode | 26.0.1 (SDK iOS 26 — нужен для `BGContinuedProcessingTask` и Liquid Glass) |
| Swift | 6.2 |
| Tuist | 4.209.0 (Homebrew) |
| Симуляторы | iOS 17.0, 17.2, 18.6, 26.0 |

## Принятые решения

- **Архитектура — TCA 1.26** (The Composable Architecture): у каждого экрана `@Reducer` + View, состояние — `@ObservableState`-структуры. TCA подключена через `Tuist/Package.swift` (`tuist install`), версии зафиксированы в `Tuist/Package.resolved`.
- **Tuist:** один `Project.swift` со всеми таргетами; граф модулей описан в одном месте — `Tuist/ProjectDescriptionHelpers/Module.swift`. Разделить на несколько проектов в workspace можно позже без изменения кода.
- **Тип модулей:** `.staticFramework`, внешние пакеты — тоже статические (в приложении одна копия TCA и swift-dependencies). Если SwiftUI Previews начнут сбоить — переключить Debug-сборку на динамические фреймворки через helper (вместе с пакетами Point-Free).
- **Сгенерированные файлы** (`*.xcodeproj`, `*.xcworkspace`, `Derived/`) — в `.gitignore`; источник правды — манифесты Tuist.
- **Платформы:** `destinations: [.iPhone, .iPad]`, deployment target iOS 17.0.
- **Swift 6** со строгой проверкой конкурентности. `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` — только в `DesignSystem` и `App`: макрос `@Reducer` с ней не компилируется («circular reference»), а View и так изолированы на MainActor через протокол `View`. В Core-модулях — без изоляции по умолчанию.
- **Язык:** `developmentRegion: "ru"`.
- **Строки:** у каждого модуля свой `Localizable.xcstrings`, в коде `Text("…", bundle: .module)` / `LocalizedStringResource("…", bundle: .module)`. У статических фреймворков Tuist кладёт каталог в отдельный bundle-таргет, и Xcode его не синхронизирует — каталоги обновляет `scripts/sim.sh build` через `xcstringstool sync`.
- **Зависимости между слоями:** клиенты зависимостей (`@DependencyClient`, swift-dependencies) объявлены в `SpacelyCore` вместе с `testValue` и `previewValue`; живые реализации — в Core-модулях, подключаются только в `App` (`AppDependencies`, composition root через `prepareDependencies`).
- **Навигация:** фичи друг от друга не зависят и сообщают о намерениях `delegate`-действиями; переходы решает модуль `AppFeature`. Одно состояние (`StackState` + `@Presents destination`) рисуется `NavigationStack` в compact width и `NavigationSplitView` в regular.
- **Маршруты:** `AppRoute` полностью задаёт навигационное состояние; любой экран открывается ссылкой `spacely://…` или аргументом запуска `-SpacelyRoute …` (см. «Разработка с Claude»).
- **Тесты:** Swift Testing (`import Testing`), редьюсеры — через `TestStore`. UI-тесты — XCTest (`App/UITests`).
- **Форматирование:** `swift format` из тулчейна Xcode, настройки в `.swift-format`.
- **Контроль графа:** `tuist graph` и `tuist inspect dependencies --only implicit` — ловят неявные импорты между модулями.
- **Расчёты — в `SpacelyCore`, без PhotoKit:** сканер превращает `PHAsset` в `MediaItem`, дальше всё считается по нему. Правила спецификации (500 МБ, 20%, 90%, качество скриншотов ≥ 0,8) — в `CompressionRules`; калибруемые коэффициенты — в `CompressionTuning.default`, калибровка этапа 3 меняет только их.
- **Модель оценки экономии:** видео — целевой битрейт × длительность; фото — байт на пиксель (снимок камеры / скриншот) × пиксели результата × e^(k·Δкачества). Битрейт пресета задан для кадра размером с рамку разрешения и уменьшается для меньшего кадра как (пиксели)^0,75; H.264 получает ×1,5. Неизвестный битрейт звука — 160 кбит/с, но не больше половины файла. Прогноз никогда не больше оригинала.
- **SwiftData:** версионированная схема (`SchemaV1` + `SpacelyMigrationPlan`), плоские модели без связей, перечисления хранятся строками / битовыми масками. Модели внутренние, наружу хранилища (`ScanCacheStore`, `QueueStore`, `HistoryStore` — `ModelActor`) отдают доменные типы. Настройки пачки хранятся JSON-ом. **Один `ModelContainer` на процесс** (см. «Технические риски»).

## Структура репозитория

```
Spacely/
├── CLAUDE.md                       # инструкции для Claude Code
├── .claude/skills/                 # проектные скилы: simulator, new-feature
├── .swift-format
├── Tuist.swift
├── Project.swift
├── Tuist/
│   ├── Package.swift               # TCA и swift-dependencies
│   └── ProjectDescriptionHelpers/
│       ├── Module.swift            # описание модулей и их зависимостей
│       └── Settings.swift          # константы (Bundle ID) и общие build settings
├── Configurations/
│   ├── Base.xcconfig               # в git; #include? "Signing.local.xcconfig"
│   └── Signing.local.xcconfig      # вне git; DEVELOPMENT_TEAM (пример — *.example)
├── App/
│   ├── Sources/                    # @main, аргументы запуска, AppDependencies, DebugBridge
│   ├── Resources/                  # Assets (AccentColor, AppIcon), Localizable.xcstrings, PrivacyInfo.xcprivacy
│   └── UITests/                    # XCUITest-сценарии со скриншотами
├── Modules/
│   ├── Core/<Name>/{Sources,Resources?,Tests}
│   ├── UI/DesignSystem/{Sources,Resources,Tests}
│   ├── Features/<Name>/{Sources,Resources,Tests}   # в т. ч. AppFeature
│   └── Testing/TestSupport/Sources
├── scripts/sim.sh                  # сборка, запуск, маршруты, скриншоты, тесты
└── Fixtures/                       # тестовые медиа, вне git
```

## Модули

| Слой | Модуль | Ответственность | Зависит от |
| --- | --- | --- | --- |
| Core | `SpacelyCore` | Доменные типы (медиа, категории), пресеты из спецификации, `CompressionSettings`, `SaveMode`, оценка экономии, клиенты зависимостей с `testValue` / `previewValue` | swift-dependencies |
| Core | `Persistence` | SwiftData-модели: кэш сканера, очередь, история сжатых `localIdentifier`, статистика | `SpacelyCore` |
| Core | `PhotoLibrary` | PhotoKit: авторизация, выборки, загрузка из iCloud, `FileSizeProvider` (KVC `fileSize` + запасная оценка) | `SpacelyCore` |
| Core | `LibraryScanner` | Классификация, исключения, расчёт экономии, инкрементальные обновления | `SpacelyCore`, `Persistence` |
| Core | `PhotoCompressor` | ImageIO, HEIC, масштаб, EXIF, цветовой профиль | `SpacelyCore` |
| Core | `VideoCompressor` | `AVAssetReader` + `AVAssetWriter`, HEVC / H.264, HDR, звук | `SpacelyCore` |
| Core | `LibraryWriter` | Создание ассета, перенос метаданных, пакетное удаление | `SpacelyCore` |
| Core | `CompressionQueue` | `actor`-очередь, возобновление, фоновая работа, перегрев | `SpacelyCore`, `Persistence` |
| UI | `DesignSystem` | Акцентный цвет, цифра экономии, индикатор хранилища, карточки категорий, haptics | — |
| Фича | `OnboardingFeature` | Онбординг, запрос доступа, заглушка при отказе | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `OverviewFeature` | Обзор: хранилище, «Можно освободить ≈ X», категории, баннер ограниченного доступа, `PhotosPicker` | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `MediaBrowserFeature` | Сетка медиа, бейджи, сортировка, фильтры, выбор, контекстное меню | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `CompressionSetupFeature` | Шторка: пресеты, «Дополнительно», «Заменить / Копия», прогноз | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `CompressionRunFeature` | Прогресс и результат, удаление оригиналов, инструкция про «Недавно удалённые» | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `ComparisonFeature` | Сравнение до/после, зум | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `SettingsFeature` | Значения по умолчанию, геолокация, исключения, статистика | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `AppFeature` | Корневой редьюсер: навигация между фичами, `AppRoute`, deep links, `AppView` (стек / три колонки) | все фичи, `DesignSystem`, `SpacelyCore`, TCA |
| Тесты | `TestSupport` | Хелперы тестов, доступ к фикстурам (фейковые данные для превью — `previewValue` клиентов в `SpacelyCore`) | `SpacelyCore` |
| App | `Spacely` | `@main`, аргументы запуска, composition root (`AppDependencies`), `ModelContainer`, отладочный мост | все модули |

## Этапы

Этапы 2–5 (Core) и 6 (UI) можно вести параллельно: фичи разрабатываются на фейках из `TestSupport`.

### Этап 0. Каркас проекта

- [x] `Tuist.swift`, `Project.swift`, helpers `Module` и `Settings`, TCA через `Tuist/Package.swift`
- [x] Пустые модули из таблицы выше с тестовыми таргетами
- [x] `.gitignore` для сгенерированных файлов
- [x] `Configurations/Base.xcconfig` с необязательным `Signing.local.xcconfig` (см. «Подпись»)
- [x] Info.plist: `NSPhotoLibraryUsageDescription`, `NSPhotoLibraryAddUsageDescription` (на русском), `BGTaskSchedulerPermittedIdentifiers`, схема `spacely://`
- [x] `PrivacyInfo.xcprivacy`, AccentColor (временный бирюзово-зелёный, варианты для тёмной темы и высокого контраста), `Localizable.xcstrings` в App
- [x] Оболочка навигации на TCA: экраны-заглушки, `NavigationStack` в compact width, `NavigationSplitView` в regular
- [x] Маршруты `AppRoute`, аргументы запуска, режим моков, `scripts/sim.sh`, UI-тесты, скилы Claude

**Готово, когда:** `tuist generate` проходит, приложение запускается на симуляторах iPhone и iPad (iOS 17 и 26), `tuist graph` совпадает со схемой модулей.

**Проверено 15.11.2026:** 21 юнит-тест на iOS 26.0 и 17.0, 2 UI-теста на iOS 26.0; запуск на iPhone 17 Pro и iPad Pro 13″ (iOS 26.0), iPhone 15 Pro (iOS 17.0), iPad Pro 11″ (iOS 17.2); неявных импортов нет.

## Разработка с Claude

Приложение устроено так, чтобы Claude мог сам открыть нужный экран, посмотреть на него и пройти сценарий.
Подробности — в `CLAUDE.md` и скиле `.claude/skills/simulator`.

| Что | Как |
| --- | --- |
| Открыть экран | `scripts/sim.sh run -r browser/videos` или `scripts/sim.sh open settings` — маршрут задаёт всё состояние навигации |
| Фейковые данные | `--mock` → `-SpacelyMock YES` → `previewValue` всех клиентов (только Debug) |
| Лог действий | `--log-actions` → `_printChanges()`; stdout приложения пишется в файл (`scripts/sim.sh log`) |
| Текущее состояние | `scripts/sim.sh state` — Darwin-уведомление → `customDump(AppFeature.State)` (только Debug) |
| Скриншот | `scripts/sim.sh shot <имя>` → `.build/screenshots/` |
| Нажатия и сценарии | XCUITest в `App/UITests` + `scripts/sim.sh uitest`; элементы — по `accessibilityIdentifier("<экран>.<элемент>")` |
| iPad / iOS 17 | `-d "iPad Pro 13-inch (M4)"`, `-o 17.0` |

Каждый новый экран получает маршрут, `accessibilityIdentifier` у интерактивных элементов и `previewValue` у новых клиентов.

### Этап 1. Доменная модель и хранение

- [x] Типы медиа и категорий: видео, крупные видео (> 500 МБ), ProRAW / RAW, скриншоты, фото — `MediaItem`, `MediaKind`, `PhotoFormat` (по UTI), `MediaTraits`, `MediaItem.categories`
- [x] Пресеты видео и фото из спецификации, расширенные настройки — `CompressionPreset`, `VideoSettings`, `PhotoSettings`, `CompressionSettings` (распознаёт «Свои»), `SaveMode`
- [x] Расчёт целевых параметров: битрейт ≤ исходного, разрешение ≤ исходного, правило 90%, порог «Не стоит сжимать» (< 20%) — `VideoTarget`, `PhotoTarget`, `SavingsEstimator`, `CompressionRules`
- [x] Правила исключений по умолчанию (домен) — `ExclusionReason`, `ExclusionSettings`
- [x] Доменные типы очереди и истории — `CompressionBatch`, `CompressionJob`, `CompressionRecord`, `CompressionStatistics`
- [x] SwiftData-модели: кэш сканера, задачи очереди, история сжатых файлов — `Persistence`
- [x] Юнит-тесты на расчёты и пресеты

**Готово, когда:** вся логика расчётов покрыта тестами и не зависит от PhotoKit.

**Проверено 16.11.2026:** 83 юнит-теста (50 — `SpacelyCore`, 14 — `Persistence`) на iOS 26.0 и 17.0; пример из спецификации (минута 4K60 ≈ 400 МБ → 35–40 МБ) — тестом; неявных импортов нет.

### Этап 2. Галерея и сканер

- [ ] Авторизация: полный, ограниченный доступ, отказ
- [ ] `FileSizeProvider`: KVC `fileSize` + запасная оценка по длительности, разрешению и типу
- [ ] `PHAsset` → `MediaItem`: формат по `uniformTypeIdentifier` ресурса, признаки (`MediaTraits`) из `mediaSubtypes` и `sourceType`; категории считает домен
- [ ] Исключения по умолчанию: заполнить признаки замедленных, кинематографических, пространственных видео, общих альбомов; уже сжатые — по `HistoryStore.compressedAssetIDs()` (правила — `ExclusionReason`)
- [ ] Суммы экономии по категориям и «Можно освободить ≈ X» (без двойного счёта «Крупных видео»)
- [ ] Прогресс сканирования через `AsyncStream`, кэш в SwiftData (`ScanCacheStore`); хранение `PHPersistentChangeToken`
- [ ] Инкрементальные обновления через `PHPhotoLibraryChangeObserver`
- [ ] Замер производительности на библиотеке из 50 000 файлов (на устройстве)

**Готово, когда:** сканер выдаёт суммы экономии по категориям, повторный запуск обрабатывает только изменения.

### Этап 3. Движок сжатия

- [ ] Общий протокол компрессора: вход — файл и параметры, выход — временный файл + прогресс, поддержка отмены
- [ ] `PhotoCompressor`: HEIC, качество, длинная сторона, EXIF, Display P3, HDR; правило для PNG-скриншотов (качество ≥ 0,8, исходное разрешение); RAW → HEIC
- [ ] `VideoCompressor`: HEVC / H.264, битрейт, разрешение, FPS, AAC или удаление звука, `preferredTransform`, 10-бит HDR (HLG / Dolby Vision), перевод в SDR для H.264
- [ ] Проверка результата: файл читается, длительность совпадает, размер < 90% оригинала
- [ ] Набор тестовых медиа в `Fixtures/`: 4K60, 1080p, HDR, скринкаст, ProRAW, PNG, JPEG
- [ ] Калибровка пресетов и коэффициентов оценки экономии (`CompressionTuning.default`, значения пресетов)
- [ ] Подобрать `qualitySizeExponent` под реальную зависимость размера HEIC от `kCGImageDestinationLossyCompressionQuality`

**Готово, когда:** все типы из набора сжимаются по пресетам; значения пресетов уточнены по результатам калибровки.

### Этап 4. Запись в библиотеку

- [ ] Проверка свободного места: прогноз + 500 МБ запаса + место под загрузку из iCloud
- [ ] Загрузка оригинала из iCloud с отдельным прогрессом
- [ ] Создание ассета через `PHAssetCreationRequest` и перенос метаданных в одном `performChanges`: дата съёмки, геолокация (с учётом настройки «Удалять геолокацию»), избранное, скрытое, обычные альбомы
- [ ] Пакетное удаление оригиналов одним `deleteAssets`
- [ ] Интеграционные тесты на перенос каждого поля (симулятор с выданным доступом к фото)

**Готово, когда:** тесты подтверждают перенос всех метаданных из таблицы спецификации.

### Этап 5. Очередь сжатия

- [ ] `CompressionQueue` как `actor`, состояние в SwiftData (`QueueStore`: пачки, задачи, `resetInterruptedJobs`); история — `HistoryStore`
- [ ] Тестам с SwiftData вне `Persistence` нужен общий контейнер: перенести `TestContainer` в `TestSupport` (TestSupport начнёт зависеть от `Persistence`)
- [ ] Видео — по одному, фото — до 4 параллельно; файлы обрабатываются по одному, без накопления временных файлов
- [ ] Возобновление после прерывания, баннер «Сжатие прервано: готово N из M»
- [ ] Ошибка одного файла не останавливает очередь; список неудач с «Повторить»
- [ ] Пауза при `thermalState` `.serious` / `.critical`
- [ ] Фон: `beginBackgroundTask` на iOS 17–25, `BGContinuedProcessingTask` под `#available(iOS 26, *)`; `isIdleTimerDisabled` на время сжатия

**Готово, когда:** очередь переживает сворачивание, выгрузку из памяти и перегрев без потери готовых файлов.

### Этап 6. Интерфейс

Экраны и компоненты делаются по [макетам](https://claude.ai/artifact/C1eEggQ9KaNrgsQ4KXYkGG#page-dcb81aee8d83).

- [ ] `DesignSystem`: акцентный цвет (тёмная тема, высокий контраст), цифра экономии с `.contentTransition(.numericText())`, индикатор хранилища, карточки категорий, `.sensoryFeedback`
- [ ] Онбординг и состояния доступа
- [ ] Обзор + ручной выбор через `PhotosPicker`
- [ ] Сетка медиа: превью через `PHCachingImageManager`, бейджи «1,2 ГБ → ≈180 МБ», сортировка, фильтры, «Выбрать все»
- [ ] Шторка настроек сжатия с прогнозом
- [ ] Прогресс и результат, удаление оригиналов, инструкция про «Недавно удалённые»
- [ ] Настройки
- [ ] iPad: три колонки, `GridItem(.adaptive)`, сочетания ⌘A / ↩ / Esc, hover, контекстное меню; ширина колонок в портрете (сейчас `.balanced` + все колонки — на iPad 11″ правая колонка узкая); выбор в боковой панели через `List(selection:)`
- [ ] Показ онбординга по статусу доступа к галерее (сейчас — только маршрутом `onboarding`)
- [ ] «Исключить из сканирования» (контекстное меню): нужна модель ручных исключений — новая версия схемы `SchemaV2`
- [ ] `ModelContainer.spacely()` создаётся в `App` один раз и передаётся живым реализациям клиентов

**Готово, когда:** основной сценарий «Освободить место» проходит целиком на iPhone и iPad.

### Этап 7. Live Photo и сравнение до/после

- [ ] Live Photo: сжатие кадра и парного видео, сохранение парой; режим «в статичное фото»; учесть парное видео в `MediaItem.fileSize` и в прогнозе (сейчас считается только кадр)
- [ ] Сравнение до/после: быстрый фрагмент видео (3–5 с) или кадр, ползунок, зум до 100%

Сравнение — последним: открытый вопрос в спецификации может перенести его в версию 1.1.

### Этап 8. Полировка и релиз

- [ ] Доступность: Dynamic Type до accessibility-размеров (сетка → список), VoiceOver, «Уменьшение движения», контраст ≥ 4,5:1
- [ ] Локализация: plural-варианты, проверка длины русских строк
- [ ] Иконка (Icon Composer, тёмный и тонированный варианты)
- [ ] Privacy Manifest, анкета приватности «Данные не собираются»
- [ ] TestFlight

## Подпись и Team ID

Team ID пока нет — на этапах 0–7 это не мешает.

- **Симулятор** — подпись не нужна.
- **Своё устройство** — можно использовать Personal Team (бесплатный Apple ID в Xcode); профиль действует 7 дней.
- **TestFlight и App Store** — нужен платный Apple Developer Program.

`DEVELOPMENT_TEAM` задаётся в `Configurations/Signing.local.xcconfig` (вне git), который подключается из `Base.xcconfig` через необязательный `#include?`. Без этого файла проект генерируется и собирается для симулятора.

## Технические риски

| Риск | Что делаем |
| --- | --- |
| SwiftData на iOS 17 нестабилен (связи, `@ModelActor`) | Плоские модели без связей, тесты на симуляторе iOS 17. **Подтверждено на этапе 1:** если в процессе живут два `ModelContainer` с одной схемой, сохранение в первый падает с ошибкой 134020 — в приложении один контейнер, тесты хранилища идут последовательно на общем (`TestContainer`) |
| KVC `fileSize` перестанет работать или не пройдёт ревью | Абстракция `FileSizeProvider` с первого дня + запасная оценка |
| Строки модулей не попадают в нужный каталог | Каталог на модуль, `bundle: .module`; синхронизация `xcstringstool sync` в `scripts/sim.sh build` (подтверждено на этапе 0) |
| Previews в статических фреймворках | Динамические фреймворки в Debug как запасной вариант |
| Потеря метаданных при замене | Интеграционные тесты этапа 4 |
| Репозиторий в `~/Desktop`: процессы симулятора не читают его (TCC) | DerivedData и stdout приложения — в `~/Library/Developer/Xcode/DerivedData/Spacely-CLI`; на этапе 3 фикстуры копировать в ресурсы тестового бандла или держать вне Desktop |
| Обновления TCA ломают API (например, 2.0) | Версия зафиксирована в `Package.resolved`, обновление — отдельной задачей с прогоном всех тестов |

## Открытые вопросы

- [ ] Bundle ID (сейчас временный `app.spacely.Spacely` в `Constants.bundleId`; ещё упоминается в `scripts/sim.sh` и `App/Sources/DebugBridge.swift`)
- [ ] Team ID (до этапа 8)
- [ ] Фирменный цвет: бирюзово-зелёный или другой (на этапе 6 — временный)
- [ ] Режим сохранения по умолчанию: «Заменить» или «Копия» (временно «Заменить» — `SaveMode.default`)
- [ ] Точные значения пресетов — по итогам калибровки на этапе 3
- [ ] Сравнение до/после в MVP или в версии 1.1
