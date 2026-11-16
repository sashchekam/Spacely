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
- **Тесты:** Swift Testing (`import Testing`), редьюсеры — через `TestStore`. UI-тесты — XCTest (`App/UITests`). Код на настоящем PhotoKit — интеграционные тесты `App/IntegrationTests` (Swift Testing): таргет с `TEST_HOST` = приложение, поэтому работает с доступом, выданным приложению; Tuist линкует в бандл только `TestSupport`, модули берутся из приложения. В роли хоста приложение не поднимает интерфейс и зависимости (`LaunchOptions.isTestHost`).
- **Форматирование:** `swift format` из тулчейна Xcode, настройки в `.swift-format`.
- **Контроль графа:** `tuist graph` и `tuist inspect dependencies --only implicit` — ловят неявные импорты между модулями.
- **Расчёты — в `SpacelyCore`, без PhotoKit:** сканер превращает `PHAsset` в `MediaItem`, дальше всё считается по нему. Правила спецификации (500 МБ, 20%, 90%, качество скриншотов ≥ 0,8) — в `CompressionRules`; калибруемые коэффициенты — в `CompressionTuning.default`, калибровка этапа 3 меняет только их.
- **Модель оценки экономии:** видео — целевой битрейт × длительность; фото — размер оригинала × доля по формату (`photoSizeRatio`) × e^(k·Δкачества) × (пиксели результата / пиксели оригинала)^0,75. Доля от оригинала, а не байт на пиксель: размер оригинала уже отражает сложность снимка, и на калибровке разброс прогноза сократился с 0,30…2,40 до 0,34…1,30 (этап 3). Битрейт пресета задан для кадра размером с рамку разрешения и уменьшается для меньшего кадра как (пиксели)^0,75; H.264 получает ×1,5. Неизвестный битрейт звука — 160 кбит/с, но не больше половины файла. Прогноз никогда не больше оригинала.
- **Сканер** (`LibraryScanner`, актор): первый подписчик запускает работу; сначала публикуется кэш, затем сканер догоняет галерею — по истории изменений PhotoKit (`fetchPersistentChanges` с сохранённым `PHPersistentChangeToken`) или, если она недоступна, сканированием с нуля. `PHPhotoLibraryChangeObserver` — только сигнал «перечитать историю», поэтому первый запуск, повторный и изменения на лету идут одним путём. Токен хранится в `UserDefaults` и сохраняется только после записи изменений в кэш; пустой кэш при наличии токена → сканирование с нуля. Источник файлов — протокол `MediaLibrarySource` (`PhotoKitLibrary`, в тестах — фейк). Суммы экономии сканер не считает — это `LibrarySummary` в `SpacelyCore` (зависит от пресета и исключений пользователя).
- **Что видит сканер:** фото и видео своей галереи и общих альбомов; скрытые и синхронизированные с компьютера — нет. Размер — основной ресурс оригинала (`.photo` / `.video`; правки и парное видео Live Photo не учитываются). Признак `compressedBySpacely` берётся из `HistoryStore` при каждой публикации и в кэш не пишется. HDR сканер не определяет (нужно читать дорожки; на прогноз не влияет) — это задача компрессора.
- **Компрессоры:** общий протокол `MediaCompressor` в `SpacelyCore` — вход `CompressionInput` (локальный файл, настройки пачки, признаки из галереи), выход `CompressionOutcome` (временный файл в `CompressionWorkspace` или «Уже оптимален»), прогресс 0…1, отмена через отмену задачи (временный файл удаляется). Оба компрессора сами проверяют результат и применяют правило 90%. Клиент зависимости для очереди появится на этапе 5.
- **Фото:** `CGImageDestinationAddImageFromSource` — метаданные, ICC-профиль, ориентация (пиксели не поворачиваются) и gain map (`kCGImageDestinationPreserveGainMap`, масштабируется вместе с кадром) переносятся из исходника; GPS удаляется через `kCFNull`. Кодирование — на глобальной очереди, не на кооперативном пуле.
- **Видео:** `AVAssetReader` → `AVAssetWriter` в `.mov`, всё взаимодействие — на одной последовательной очереди. Ридер сразу декодирует в размер результата; частота кадров снижается прореживанием по ячейкам 1/fps (60 → 24 и 59,94 → 30 дают верную среднюю частоту); `preferredTransform` копируется. HDR в HEVC — 10 бит, Main10, цветовые свойства исходника; в H.264 — писатель конвертирует в BT.709. Звук: AAC не выше цели копируется как есть, иначе — AAC до стерео 48 кГц; берётся включённая AAC-дорожка. Метаданные QuickTime копируются, геолокация — если её не просили удалить. Ключевой кадр — не реже раза в 2 с.
- **Загрузка оригинала** (`PhotoKitOriginalLoader`, протокол `OriginalLoader` в `SpacelyCore`): всегда копия во временной папке, которую очередь удаляет после сжатия. Берётся текущая версия — правки «впекаются». Фото — ресурс (`fullSizePhoto` у отредактированных) через `PHAssetResourceManager.requestData` (есть отмена); видео — `requestAVAsset(.current)` и `copyItem` (на APFS — клон, локальное видео места почти не занимает). `allowsDownload: false` бросает `downloadRequired`, если оригинал только в iCloud: очередь сначала проверяет место с учётом загрузки, затем повторяет с загрузкой.
- **Запись в галерею** (`PhotoKitLibraryWriter`, протокол `MediaLibraryWriter`): новый ассет и перенос метаданных в одном `performChanges`. Дата и место берутся из «Фото», а не из файла (пользователь мог их поправить); избранное, скрытое, обычные альбомы (`albumRegular` с `canPerform(.addContent)`); имя файла — имя оригинала с новым расширением. Файл результата переезжает в галерею (`shouldMoveFile`). Удаление — один `deleteAssets` на пачку; отказ в диалоге → `LibraryError.deletionDeclined`; если удалять нечего, `performChanges` не вызывается (и диалога нет).
- **Свободное место:** `CompressionRules.requiredFreeSpace` = прогноз результата + 500 МБ + размер оригинала при загрузке из iCloud; `DiskSpaceProvider.live` читает `volumeAvailableCapacityForImportantUsage` (E174.1 в Privacy Manifest).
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
│   ├── UITests/                    # XCUITest-сценарии со скриншотами
│   └── IntegrationTests/           # тесты на настоящей галерее в процессе приложения (TEST_HOST)
├── Modules/
│   ├── Core/<Name>/{Sources,Resources?,Tests}
│   ├── UI/DesignSystem/{Sources,Resources,Tests}
│   ├── Features/<Name>/{Sources,Resources,Tests}   # в т. ч. AppFeature
│   └── Testing/TestSupport/Sources
├── scripts/sim.sh                  # сборка, запуск, маршруты, скриншоты, тесты
└── Fixtures/                       # реальные медиа для калибровки (scripts/sim.sh calibrate), вне git
```

## Модули

| Слой | Модуль | Ответственность | Зависит от |
| --- | --- | --- | --- |
| Core | `SpacelyCore` | Доменные типы (медиа, категории), пресеты из спецификации, `CompressionSettings`, `SaveMode`, оценка экономии, клиенты зависимостей с `testValue` / `previewValue` | swift-dependencies |
| Core | `Persistence` | SwiftData-модели: кэш сканера, очередь, история сжатых `localIdentifier`, статистика | `SpacelyCore` |
| Core | `PhotoLibrary` | PhotoKit: авторизация, выборки, загрузка оригинала из iCloud (`PhotoKitOriginalLoader`), `FileSizeProvider` (KVC `fileSize` + запасная оценка) | `SpacelyCore` |
| Core | `LibraryScanner` | Сканирование с кэшем, инкрементальные обновления, признак «уже сжато» | `SpacelyCore`, `Persistence`, `PhotoLibrary` |
| Core | `PhotoCompressor` | ImageIO, HEIC, масштаб, EXIF, цветовой профиль | `SpacelyCore` |
| Core | `VideoCompressor` | `AVAssetReader` + `AVAssetWriter`, HEVC / H.264, HDR, звук | `SpacelyCore` |
| Core | `LibraryWriter` | Создание ассета, перенос метаданных, пакетное удаление (`PhotoKitLibraryWriter`) | `SpacelyCore` |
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
| Тесты | `TestSupport` | Хелперы тестов, фикстуры, общий SwiftData-контейнер `TestContainer` (фейковые данные для превью — `MediaItem.previewLibrary` и `previewValue` клиентов в `SpacelyCore`) | `SpacelyCore`, `Persistence` |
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
| Калибровка прогноза | `scripts/sim.sh calibrate [photo\|video]` → `.build/calibration/*.md` (файлы из `Fixtures/`) |
| Нажатия и сценарии | XCUITest в `App/UITests` + `scripts/sim.sh uitest`; элементы — по `accessibilityIdentifier("<экран>.<элемент>")` |
| Настоящая галерея | `scripts/sim.sh integration [-o 17.0]` — доступ через `allow-photos`, тесты `SpacelyIntegrationTests` в процессе приложения, затем `LibraryDeletionUITests` удаляет созданные файлы одним диалогом |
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

- [x] Авторизация: полный, ограниченный доступ, отказ — `LibraryAccess`, `PhotoLibraryClient` (+ `.live()`); онбординг запрашивает доступ
- [x] `FileSizeProvider`: KVC `fileSize` (с проверкой, что свойство есть) + запасная оценка по длительности, разрешению и типу (`CompressionTuning.estimatedOriginalSize`)
- [x] `PHAsset` → `MediaItem`: `AssetMetadata` (снимок ассета простыми значениями) → `MediaItem`; формат по UTI основного ресурса, признаки из `mediaSubtypes`, `sourceType` и ресурсов правок
- [x] Исключения по умолчанию: признаки замедленных, кинематографических, пространственных, общих альбомов; уже сжатые — по `HistoryStore.compressedAssetIDs()`
- [x] Суммы экономии по категориям и «Можно освободить ≈ X» (без двойного счёта «Крупных видео») — `LibrarySummary`
- [x] Прогресс сканирования через `AsyncStream` (`LibraryScannerClient.updates`), кэш в SwiftData (`ScanCacheStore`); `PHPersistentChangeToken` — в `UserDefaults` (`ChangeTokenStorage`)
- [x] Инкрементальные обновления: `PHPhotoLibraryChangeObserver` → история изменений → перечитываются только затронутые файлы
- [ ] Замер производительности на библиотеке из 50 000 файлов (на устройстве): длительность сканирования с нуля пишется в unified log (`subsystem == "Spacely"`, категория `LibraryScanner`)

**Готово, когда:** сканер выдаёт суммы экономии по категориям, повторный запуск обрабатывает только изменения.

**Проверено 16.11.2026:** 125 юнит-тестов на iOS 26.0 и 17.0 (11 — сканер на фейковой галерее: прогресс, повторный запуск только с изменениями, устаревший токен, сброс кэша, изменения на лету, «уже сжато»); UI-тест `PhotoLibraryUITests` на настоящем PhotoKit (iOS 26.0 и 17.0): онбординг → доступ → сумма на обзоре. Вручную в симуляторе: 22 файла за 0,1 с, все размеры прочитаны через KVC; повторный запуск — без сканирования с нуля; добавленное фото появилось в сумме без перезапуска. Обзор пока показывает суммы в заготовке экрана; дизайн по макетам — этап 6.

### Этап 3. Движок сжатия

- [x] Общий протокол компрессора: вход — файл и параметры, выход — временный файл + прогресс, поддержка отмены — `MediaCompressor`, `CompressionInput`, `CompressionOutcome`, `CompressionError`, `CompressionWorkspace`
- [x] `PhotoCompressor`: HEIC, качество, длинная сторона, EXIF, Display P3, HDR (gain map); правило для PNG-скриншотов (качество ≥ 0,8, исходное разрешение); RAW → HEIC (через ImageIO)
- [x] `VideoCompressor`: HEVC / H.264, битрейт, разрешение, FPS, AAC или удаление звука, `preferredTransform`, 10-бит HDR (HLG / PQ), перевод в SDR для H.264; `compress(asset:)` — для композиций (замедленное видео)
- [x] Проверка результата: файл читается, длительность (±0,25 с) и размер кадра совпадают, звук на месте или удалён, размер < 90% оригинала
- [x] Синтетические фикстуры для тестов — `MediaFixtures` в `TestSupport`; прогон калибровки — `scripts/sim.sh calibrate`
- [ ] Набор реальных медиа с iPhone в `Fixtures/`: 4K60, 1080p, HDR (Dolby Vision), скринкаст, ProRAW, PNG-скриншоты, JPEG, HEIC 24 и 48 Мп. Сейчас — предварительный набор: 5 JPEG и 1 HEIC (iPhone X) из образцов симулятора, 2 PNG-скриншота и 2 скринкаста симулятора
- [ ] Калибровка пресетов и коэффициентов оценки экономии (`CompressionTuning.default`, значения пресетов) на наборе с iPhone. Для фото коэффициенты выставлены по предварительному набору; видео пока проверено только на скринкастах (факт / прогноз 0,61…1,05, кодировщик попадает в целевой битрейт ±15%)
- [x] Подобрать `qualitySizeExponent` под реальную зависимость размера HEIC от `kCGImageDestinationLossyCompressionQuality` — 2,5 (медиана наклона 2,44 на 8 файлах); заодно `photoResolutionExponent` = 0,75 (медиана 0,75)
- [ ] На реальных файлах и устройстве: ProRAW / DNG → HEIC, HDR-фото (gain map), Dolby Vision в результате, пространственный звук iPhone 16+, скорость сжатия 4K60

**Готово, когда:** все типы из набора сжимаются по пресетам; значения пресетов уточнены по результатам калибровки.

**Проверено 16.11.2026:** 163 юнит-теста на iOS 26.0 и 17.0 (11 — `PhotoCompressor`, 24 — `VideoCompressor` на синтетических фото и видео: метаданные, GPS, P3, ориентация, масштаб, скриншоты, «Уже оптимален», 60 → 30 кадр/с, HDR HLG 10 бит, HDR → SDR в H.264, звук, отмена до и во время сжатия, освобождение транскодера); неявных импортов нет. Калибровка на 10 файлах: прогноз фото — медиана факт / прогноз 0,93.

### Этап 4. Запись в библиотеку

- [x] Проверка свободного места: прогноз + 500 МБ запаса + место под загрузку из iCloud — `CompressionRules.requiredFreeSpace`, `DiskSpaceProvider` (вызывает очередь, этап 5)
- [x] Загрузка оригинала из iCloud с отдельным прогрессом — `PhotoKitOriginalLoader` (`OriginalLoader`), отмена через отмену задачи
- [x] Создание ассета через `PHAssetCreationRequest` и перенос метаданных в одном `performChanges`: дата съёмки, геолокация (с учётом настройки «Удалять геолокацию»), избранное, скрытое, обычные альбомы — `PhotoKitLibraryWriter`, `TransferredMetadata`
- [x] Пакетное удаление оригиналов одним `deleteAssets`; отказ — `LibraryError.deletionDeclined`
- [x] Интеграционные тесты на перенос каждого поля (симулятор с выданным доступом к фото) — `SpacelyIntegrationTests` (hosted, `scripts/sim.sh integration`) и UI-тест `LibraryDeletionUITests` на системный диалог удаления
- [ ] На устройстве: загрузка из iCloud при «Оптимизации хранилища» (прогресс, `downloadRequired`, отмена), клон APFS при копии локального видео (место не удваивается)

**Готово, когда:** тесты подтверждают перенос всех метаданных из таблицы спецификации.

**Проверено 16.11.2026:** 183 юнит-теста на iOS 26.0 и 17.0; 10 интеграционных тестов на настоящей галерее (iOS 26.0 и 17.0): оригинал фото и видео загружается байт в байт, у сжатых фото и видео совпадают дата и место из «Фото» (отличные от GPS в файле), избранное, альбомы, имя `IMG_….HEIC` / `.MOV`; «Удалять геолокацию» убирает место; файл результата переезжает в галерею; без оригинала — `assetNotFound`. UI-тест: отказ в диалоге оставляет все файлы, подтверждение удаляет пачку одним диалогом. Скрытые файлы при заблокированном альбоме «Скрытые» PhotoKit не отдаёт вовсе (iOS 17 и 26) — перенос признака проверен только по правилам, на настоящем ассете — нельзя.

### Этап 5. Очередь сжатия

- [ ] `CompressionQueue` как `actor`, состояние в SwiftData (`QueueStore`: пачки, задачи, `resetInterruptedJobs`); история — `HistoryStore`
- [x] Тестам с SwiftData вне `Persistence` нужен общий контейнер: `TestContainer` перенесён в `TestSupport` (сделано на этапе 2)
- [ ] Клиент зависимости компрессоров в `SpacelyCore` (`MediaCompressorClient` поверх `MediaCompressor`), живая реализация — `PhotoCompressor` + `VideoCompressor` в `AppDependencies`; так же — `OriginalLoader`, `MediaLibraryWriter`, `DiskSpaceProvider`
- [ ] Порядок обработки файла: `loadOriginal(allowsDownload: false)` → при `downloadRequired` проверка места с загрузкой и повтор с загрузкой → проверка места → сжатие → `save` → удаление копии оригинала и остатка результата; оригинал — в список на удаление («Заменить»)
- [ ] Live Photo до этапа 7 в очередь не брать (иначе станут статичными: пишется только кадр); замедленное видео — через `VideoCompressor.compress(asset:)` (загрузчик получает `AVComposition` и сейчас бросает `unsupportedFormat`)
- [ ] Видео — по одному, фото — до 4 параллельно; файлы обрабатываются по одному, без накопления временных файлов; при запуске очередь чистит `CompressionWorkspace.defaultDirectory`
- [ ] Созданный ассет записывается в `HistoryStore` до того, как сканер увидит его в галерее (или сканер перечитывает историю после пачки) — иначе результат сжатия попадёт в «Можно освободить»
- [ ] Возобновление после прерывания, баннер «Сжатие прервано: готово N из M»
- [ ] Ошибка одного файла не останавливает очередь; список неудач с «Повторить»
- [ ] Пауза при `thermalState` `.serious` / `.critical`
- [ ] Фон: `beginBackgroundTask` на iOS 17–25, `BGContinuedProcessingTask` под `#available(iOS 26, *)`; `isIdleTimerDisabled` на время сжатия

**Готово, когда:** очередь переживает сворачивание, выгрузку из памяти и перегрев без потери готовых файлов.

### Этап 6. Интерфейс

Экраны и компоненты делаются по [макетам](https://claude.ai/artifact/C1eEggQ9KaNrgsQ4KXYkGG#page-dcb81aee8d83).

- [ ] `DesignSystem`: акцентный цвет (тёмная тема, высокий контраст), цифра экономии с `.contentTransition(.numericText())`, индикатор хранилища, карточки категорий, `.sensoryFeedback`
- [ ] Онбординг и состояния доступа
- [ ] Обзор + ручной выбор через `PhotosPicker` (сейчас — заготовка: сумма, суммы категорий и прогресс сканера без дизайна)
- [ ] Настройки пользователя (пресет по умолчанию, исключения) → `LibrarySummary` на обзоре и в списке (сейчас — значения по умолчанию)
- [ ] Ограниченный доступ: баннер, `presentLimitedLibraryPicker`; отказ — заглушка с «Открыть Настройки»; после смены доступа — `LibraryScannerClient.rescan`
- [ ] Сетка медиа: превью через `PHCachingImageManager`, бейджи «1,2 ГБ → ≈180 МБ», сортировка, фильтры, «Выбрать все»
- [ ] Шторка настроек сжатия с прогнозом
- [ ] Прогресс и результат, удаление оригиналов, инструкция про «Недавно удалённые»
- [ ] Настройки
- [ ] iPad: три колонки, `GridItem(.adaptive)`, сочетания ⌘A / ↩ / Esc, hover, контекстное меню; ширина колонок в портрете (сейчас `.balanced` + все колонки — на iPad 11″ правая колонка узкая); выбор в боковой панели через `List(selection:)`
- [ ] Показ онбординга по статусу доступа к галерее (сейчас — только маршрутом `onboarding`)
- [ ] «Исключить из сканирования» (контекстное меню): нужна модель ручных исключений — новая версия схемы `SchemaV2`
- [x] `ModelContainer.spacely()` создаётся в `App` один раз и передаётся живым реализациям клиентов (сделано на этапе 2, `AppDependencies`)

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
| `simctl privacy grant photos` не действует на PhotoKit (статус остаётся `notDetermined`, iOS 17 и 26) | Доступ выдаёт UI-тест через системный диалог: `scripts/sim.sh allow-photos`. Открытый диалог при перезапуске приложения iOS 17 засчитывает как отказ — сброс `scripts/sim.sh privacy reset photos` |
| История изменений PhotoKit недоступна или токен устарел | Сканирование с нуля с удалением пропавших файлов из кэша; токен сохраняется только после записи кэша |
| Репозиторий в `~/Desktop`: процессы симулятора не читают его (TCC) | DerivedData и stdout приложения — в `~/Library/Developer/Xcode/DerivedData/Spacely-CLI`; `calibrate` копирует туда `Fixtures/` и передаёт путь через `TEST_RUNNER_SPACELY_FIXTURES` |
| HEVC в симуляторе кодируется программно (×0,1–0,7 реального времени); Dolby Vision и пространственный звук там не проверить | Функциональные тесты — на коротких синтетических видео; скорость, Dolby Vision 8.4 (метаданные генерирует VideoToolbox при HLG) и звук iPhone 16+ — на устройстве |
| Скрытые файлы: при заблокированном альбоме «Скрытые» (по умолчанию с iOS 16) PhotoKit не отдаёт их даже с `includeHiddenAssets` (проверено на iOS 17.0 и 26.0) | Сканер их не видит — сжимать нечего; признак «Скрытое» переносится, когда альбом открыт; сохранённый скрытый результат не перепроверяется выборкой |
| Удаление из галереи всегда требует системного подтверждения — юнит-тест его не нажмёт | Пакетное удаление проверяет UI-тест `LibraryDeletionUITests` через отладочный экран (`-SpacelyDeletionCheck YES`); он же убирает файлы интеграционных тестов (скрытые остаются в «Скрытых» симулятора — по одному за прогон) |
| Обновления TCA ломают API (например, 2.0) | Версия зафиксирована в `Package.resolved`, обновление — отдельной задачей с прогоном всех тестов |

## Открытые вопросы

- [ ] Bundle ID (сейчас временный `app.spacely.Spacely` в `Constants.bundleId`; ещё упоминается в `scripts/sim.sh` и `App/Sources/DebugBridge.swift`)
- [ ] Team ID (до этапа 8)
- [ ] Фирменный цвет: бирюзово-зелёный или другой (на этапе 6 — временный)
- [ ] Режим сохранения по умолчанию: «Заменить» или «Копия» (временно «Заменить» — `SaveMode.default`)
- [ ] Точные значения пресетов — по итогам калибровки на этапе 3
- [ ] Сравнение до/после в MVP или в версии 1.1
- [ ] Обычные HEIC 12 Мп с iPhone при «Сбалансированно» (качество 0,7, без уменьшения) теряют лишь ~13% (калибровка, один снимок iPhone X) — ниже порога 20%, такие фото по умолчанию не выбираются; 24 и 48 Мп уменьшаются до 12 Мп и экономят ~50%. Подтвердить на свежих iPhone и решить: снижать качество фото в пресете, уменьшать до меньшей стороны или принять, что 12 Мп HEIC почти не сжимаются (спецификация: «обычные HEIC с iPhone сжимаются умеренно»)
- [ ] «Оптимизация хранилища» iCloud: у таких файлов на устройстве только уменьшенная копия, и сжатие освобождает место в iCloud, а не на iPhone. Сейчас сканер считает полный размер оригинала. Публичного API, чтобы узнать, есть ли оригинал на устройстве, нет (недокументированный KVC `locallyAvailable` у `PHAssetResource`) — показывать ли такие файлы отдельно и честно ли включать их в «Можно освободить»
