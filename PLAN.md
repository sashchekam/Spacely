# Spacely — план разработки iOS-приложения

Основа — [спецификация](<Spacely — спецификация iOS-приложения для сжатия фото и видео.md>) и [макеты](https://claude.ai/artifact/C1eEggQ9KaNrgsQ4KXYkGG#page-dcb81aee8d83).
Стек: SwiftUI + The Composable Architecture, iOS / iPadOS 17+, Tuist для многомодульности. Сторонние зависимости — TCA (вместе с пакетами Point-Free, которые она тянет: swift-dependencies, swift-sharing и др.) и Firebase Remote Config (только модуль `RemoteConfigStore`).

## Окружение

| Инструмент | Версия |
| --- | --- |
| Xcode | 26.0.1 (SDK iOS 26 — нужен для `BGContinuedProcessingTask` и Liquid Glass) |
| Swift | 6.2 |
| Tuist | 4.209.0 (Homebrew) |
| Симуляторы | iOS 17.0, 17.2, 18.6, 26.0 |

## Принятые решения

- **Архитектура — TCA 1.26** (The Composable Architecture): у каждого экрана `@Reducer` + View, состояние — `@ObservableState`-структуры. TCA подключена через `Tuist/Package.swift` (`tuist install`), версии зафиксированы в `Tuist/Package.resolved`. Включён трейт `ComposableArchitecture2Deprecations`: код пишется на API, которое останется в TCA 2.0 (скоуп без `state:`, `\.$destination`, без `.concatenate`, новый `onChange`), остальное компилятор помечает предупреждением.
- **Tuist:** один `Project.swift` со всеми таргетами; граф модулей описан в одном месте — `Tuist/ProjectDescriptionHelpers/Module.swift`. Разделить на несколько проектов в workspace можно позже без изменения кода.
- **Тип модулей:** `.staticFramework`, внешние пакеты — тоже статические (в приложении одна копия TCA и swift-dependencies). Если SwiftUI Previews начнут сбоить — переключить Debug-сборку на динамические фреймворки через helper (вместе с пакетами Point-Free).
- **Сгенерированные файлы** (`*.xcodeproj`, `*.xcworkspace`, `Derived/`) — в `.gitignore`; источник правды — манифесты Tuist.
- **Платформы:** `destinations: [.iPhone, .iPad]`, deployment target iOS 17.0.
- **Swift 6** со строгой проверкой конкурентности. `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` — только в `DesignSystem` и `App`: макрос `@Reducer` с ней не компилируется («circular reference»), а View и так изолированы на MainActor через протокол `View`. В Core-модулях — без изоляции по умолчанию.
- **Языки интерфейса:** русский, английский, испанский, немецкий, французский, упрощённый китайский (`Constants.localizations`, `AppLanguage`). Строки в коде и исходный язык каталогов — русский, а `developmentRegion` — `en`: так iOS сама берёт английский, если ни один язык пользователя не поддерживается.
- **Выбор языка в приложении** (Настройки → «Язык»): «Как в системе» или любой из шести. Выбор — собственный `AppleLanguages` приложения (`LanguageClient`), тот же ключ, что пишет системный «Настройки → Spacely → Язык», поэтому они не расходятся; в `UserSettings` его нет. iOS выбирает локализацию только при запуске, поэтому после смены настройки предлагают закрыть приложение (`exit(0)` по явной кнопке; сам перезапуститься iOS-процесс не может). Виджет живёт в своём процессе и получает выбор через запись снимка в App Group (`WidgetSnapshotStore.Record.language`).
- **Строки:** у каждого модуля свой `Localizable.xcstrings`, в коде `Text("…", bundle: .module)` / `LocalizedStringResource("…", bundle: .module)`. У статических фреймворков Tuist кладёт каталог в отдельный bundle-таргет, и Xcode его не синхронизирует — каталоги обновляет `scripts/sim.sh build` через `xcstringstool sync`, затем `scripts/xcstrings.py` проставляет русские значения (иначе в бандле нет `ru.lproj`) и печатает строки без перевода. Тексты `Info.plist` (запрос доступа к фото, быстрые действия) — в `App/Resources/InfoPlist.xcstrings`.
- **Язык тестов:** юнит- и интеграционные тесты идут на русском с регионом RU (опции схемы), UI-тесты — в отдельной схеме `SpacelyUITests` без языка: Xcode передаёт язык схемы и приложению, и он перекрыл бы выбор в настройках (`LanguageUITests`). Остальные UI-тесты сами запускают приложение на русском (`-AppleLanguages (ru)`).
- **Зависимости между слоями:** клиенты зависимостей (`@DependencyClient`, swift-dependencies) объявлены в `SpacelyCore` вместе с `testValue` и `previewValue`; живые реализации — в Core-модулях, подключаются только в `App` (`AppDependencies`, composition root через `prepareDependencies`).
- **Навигация:** фичи друг от друга не зависят и сообщают о намерениях `delegate`-действиями; переходы решает модуль `AppFeature`. Одно состояние (`StackState` + `@Presents destination`) рисуется `NavigationStack` в compact width и `NavigationSplitView` в regular.
- **Маршруты:** `AppRoute` полностью задаёт навигационное состояние; любой экран открывается ссылкой `spacely://…` или аргументом запуска `-SpacelyRoute …` (см. «Разработка с Claude»). Пока пользователя не спросили о доступе к галерее, ссылка открывает экран под онбордингом, а не закрывает его.
- **Быстрые действия на иконке** (долгое нажатие): «Сжать видео», «Сжать скриншоты», «Сжать фото», «Выбрать вручную» — статические `UIApplicationShortcutItems` в `Project.swift` (доступны сразу после установки; система показывает не больше четырёх, поэтому без RAW и «Крупных видео»). Тип действия — ссылка `AppRoute` (`spacely://browser/videos`, `spacely://pick`), её открывает `QuickActions` в `App`: работающему приложению действие приходит в `windowScene(_:performActionFor:)`, при запуске — в `scene(_:willConnectTo:options:)` делегата сцены (`AppDelegate` задаёт его через `UISceneConfiguration.delegateClass`, окно по-прежнему создаёт SwiftUI). `configurationForConnecting` для этого не годится: у восстановленной сессии сцены он не вызывается.
- **Тесты:** Swift Testing (`import Testing`), редьюсеры — через `TestStore`. UI-тесты — XCTest (`App/UITests`). Код на настоящем PhotoKit — интеграционные тесты `App/IntegrationTests` (Swift Testing): таргет с `TEST_HOST` = приложение, поэтому работает с доступом, выданным приложению; Tuist линкует в бандл только `TestSupport`, модули берутся из приложения. В роли хоста приложение не поднимает интерфейс и зависимости (`LaunchOptions.isTestHost`).
- **Форматирование:** `swift format` из тулчейна Xcode, настройки в `.swift-format`; запускается через `scripts/lint.sh --fix`, потому что схлопывает `{ }` в `{}`.
- **Линтер:** SwiftLint (Homebrew), правила в `.swiftlint.yml`, запуск — `scripts/lint.sh`. Пока только правила проекта (`only_rules: [custom_rules]`): пустые скобки `{ }` и атрибут свойства на строке над `var`/`let`. Правила — регулярки: SwiftLint их не исправляет, это делает `scripts/lint-autofix.py`. Прогон обязателен в конце работы Claude — Stop-хук `.claude/hooks/lint-on-stop.sh`.
- **Контроль графа:** `tuist graph` и `tuist inspect dependencies --only implicit` — ловят неявные импорты между модулями.
- **Расчёты — в `SpacelyCore`, без PhotoKit:** сканер превращает `PHAsset` в `MediaItem`, дальше всё считается по нему. Правила спецификации (500 МБ, 20%, 90%, качество скриншотов ≥ 0,8) — в `CompressionRules`; калибруемые коэффициенты — в `CompressionTuning.default`, калибровка этапа 3 меняет только их.
- **Модель оценки экономии:** видео — целевой битрейт × длительность; фото — размер оригинала × доля по формату (`photoSizeRatio`) × e^(k·Δкачества) × (пиксели результата / пиксели оригинала)^0,75. Live Photo — кадр как фото плюс парное видео как видео (`VideoSource(pairedVideoOf:)`: размер известен, длительность 3 с, длинная сторона 1440 и 30 кадр/с — `CompressionTuning`, до калибровки на устройстве); без «Сохранять Live Photo» видео целиком уходит в экономию. Доля от оригинала, а не байт на пиксель: размер оригинала уже отражает сложность снимка, и на калибровке разброс прогноза сократился с 0,30…2,40 до 0,34…1,30 (этап 3). Битрейт пресета задан для кадра размером с рамку разрешения и уменьшается для меньшего кадра как (пиксели)^0,75; H.264 получает ×1,5. Неизвестный битрейт звука — 160 кбит/с, но не больше половины файла. Прогноз никогда не больше оригинала.
- **Сканер** (`LibraryScanner`, актор): первый подписчик запускает работу; сначала публикуется кэш, затем сканер догоняет галерею — по истории изменений PhotoKit (`fetchPersistentChanges` с сохранённым `PHPersistentChangeToken`) или, если она недоступна, сканированием с нуля. `PHPhotoLibraryChangeObserver` — только сигнал «перечитать историю», поэтому первый запуск, повторный и изменения на лету идут одним путём. Токен хранится в `UserDefaults` и сохраняется только после записи изменений в кэш; пустой кэш при наличии токена → сканирование с нуля. Источник файлов — протокол `MediaLibrarySource` (`PhotoKitLibrary`, в тестах — фейк). Суммы экономии сканер не считает — это `LibrarySummary` в `SpacelyCore` (зависит от пресета и исключений пользователя).
- **Что видит сканер:** фото и видео своей галереи и общих альбомов; скрытые и синхронизированные с компьютера — нет. Размер — основной ресурс оригинала (`.photo` / `.video`) плюс парное видео Live Photo (`MediaItem.pairedVideoSize`, входит в `fileSize`); правки не учитываются. Когда сканер начинает читать о файле больше, растёт версия формата кэша (`ChangeTokenStorage.cacheFormatVersion`, сейчас 2): токен хранится под новым ключом, и сканер проходит галерею с нуля, перезаписывая кэш. Признак `compressedBySpacely` берётся из `HistoryStore` при каждой публикации и в кэш не пишется. HDR сканер не определяет (нужно читать дорожки; на прогноз не влияет) — это задача компрессора.
- **Компрессоры:** общий протокол `MediaCompressor` в `SpacelyCore` — вход `CompressionInput` (локальный файл, настройки пачки, признаки из галереи, композиция `VideoTimeline`), выход `CompressionOutcome` (временный файл в `CompressionWorkspace` или «Уже оптимален»), прогресс 0…1, отмена через отмену задачи (временный файл удаляется). Оба компрессора сами проверяют результат и применяют правило 90%; с `appliesSizeRule: false` отдают результат любого размера — так сжимаются части Live Photo и кадры для сравнения.
- **Фото:** `CGImageDestinationAddImageFromSource` — метаданные, ICC-профиль, ориентация (пиксели не поворачиваются) и gain map (`kCGImageDestinationPreserveGainMap`, масштабируется вместе с кадром) переносятся из исходника; GPS удаляется через `kCFNull`. Кодирование — на глобальной очереди, не на кооперативном пуле.
- **Видео:** `AVAssetReader` → `AVAssetWriter` в `.mov`, всё взаимодействие — на одной последовательной очереди. Ридер сразу декодирует в размер результата; частота кадров снижается прореживанием по ячейкам 1/fps (60 → 24 и 59,94 → 30 дают верную среднюю частоту); `preferredTransform` копируется. HDR в HEVC — 10 бит, Main10, цветовые свойства исходника; в H.264 — писатель конвертирует в BT.709. Звук: AAC не выше цели копируется как есть, иначе — AAC до стерео 48 кГц; берётся включённая AAC-дорожка. Метаданные QuickTime копируются, геолокация — если её не просили удалить. Ключевой кадр — не реже раза в 2 с. У видео Live Photo (есть дорожка `still-image-time`) дорожки метаданных копируются как есть.
- **Загрузка оригинала** (`PhotoKitOriginalLoader`, протокол `OriginalLoader` в `SpacelyCore`): всегда копия во временной папке (`LoadedOriginal`), которую очередь удаляет после сжатия. С `includesPairedVideo` у Live Photo копируется и парное видео текущей версии (`.fullSizePairedVideo`, иначе `.pairedVideo`; нет, если Live выключен в правке — `playbackStyle`). Берётся текущая версия — правки «впекаются». Фото — ресурс (`fullSizePhoto` у отредактированных) через `PHAssetResourceManager.requestData` (есть отмена); видео — `requestAVAsset(.current)` и `copyItem` (на APFS — клон, локальное видео места почти не занимает); замедленное «Фото» отдают композицией — копируется её файл, а композиция описывается `VideoTimeline` (участки дорожек: откуда и куда), `VideoCompressor` собирает её заново (`AVMutableComposition` + `scaleTimeRange`). Микс звука (`AVAudioMix`) не переносится. `allowsDownload: false` бросает `downloadRequired`, если оригинал только в iCloud: очередь сначала проверяет место с учётом загрузки, затем повторяет с загрузкой.
- **Запись в галерею** (`PhotoKitLibraryWriter`, протокол `MediaLibraryWriter`): новый ассет и перенос метаданных в одном `performChanges`. Дата и место берутся из «Фото», а не из файла (пользователь мог их поправить); избранное, скрытое, обычные альбомы (`albumRegular` с `canPerform(.addContent)`); имя файла — имя оригинала с новым расширением. Файл результата переезжает в галерею (`shouldMoveFile`). Live Photo — один ассет из `.photo` и `.pairedVideo`: «Фото» собирают пару по идентификатору в обоих файлах (`MakerApple` «17» в кадре, `content.identifier` и `still-image-time` в видео) — его переносят компрессоры. Удаление — один `deleteAssets` на пачку; отказ в диалоге → `LibraryError.deletionDeclined`; если удалять нечего, `performChanges` не вызывается (и диалога нет).
- **Свободное место:** `CompressionRules.requiredFreeSpace` = прогноз результата + 500 МБ + размер оригинала при загрузке из iCloud; `DiskSpaceProvider.live` читает `volumeAvailableCapacityForImportantUsage` (E174.1 в Privacy Manifest).
- **Очередь** (`CompressionQueue`, актор): одна пачка за раз; зависимости — через `init` (`CompressionQueue.Services`: компрессоры, `OriginalLoader`, `MediaLibraryWriter`, `DiskSpaceProvider`, `ThermalMonitor`, `QueueActivity`), фичам — `CompressionQueueClient`. Место резервируется за каждым файлом в работе (прогноз + загрузка из iCloud): если его не хватает, пока сжимаются другие, файл ждёт их, если никого нет — ошибка «Не хватает места». Пауза (`.overheated`, `.backgroundTimeExpired`, `.interrupted`) отменяет файлы в работе, они начнутся заново; после записи в галерею файл не отменяется. Завершённая пачка хранится до `close` (экран результата, удаление оригиналов после перезапуска). Прогресс публикуется не чаще раза в 100 мс.
- **Live Photo в очереди** (`LivePhotoCompressor`): кадр и парное видео сжимаются по отдельности без правила 90%, правило — к паре целиком; части берутся сжатыми всегда (так из обеих уходит геолокация). Без «Сохранять Live Photo» — статичное фото. Замедленное видео сжимается с эффектом замедления; не выбирается по умолчанию (исключение), в шторке — предупреждение. `QueueRestriction` остался только для GIF.
- **Сравнение до/после** (`ComparisonFeature`, клиент `ComparisonClient`, живая реализация `ComparisonRenderer` в `CompressionQueue`): фото сжимается целиком, у видео — фрагмент 3 с вокруг выбранного момента (через `VideoTimeline`), сравниваются кадры в один момент (кадр из середины фрагмента — не ключевой). Кадры — до 4032 px; зум — до 100% (пиксель кадра на пиксель экрана), но не меньше 2×. Настройки — пользователя по умолчанию.
- **Сканер и очередь делят один `HistoryStore`:** очередь пишет запись сразу после `save`, сканер по `HistoryStore.changes()` перечитывает `compressedAssetIDs` и помечает результат «Уже сжато» — он не попадает в «Можно освободить». После выгрузки из памяти незавершённая задача, у оригинала которой есть запись в истории не раньше создания пачки, считается готовой (без дубля).
- **Фон** (`SystemQueueActivity`): iOS 26 — `BGContinuedProcessingTask` (идентификатор `<bundle id>.compression.<UUID>`, регистрация перед каждым запуском, `strategy = .fail`), если система не запустила задачу — `beginBackgroundTask`, как на iOS 17–25. Пока очередь работает, `isIdleTimerDisabled`. Когда время кончилось — пауза, при возврате в приложение очередь продолжает сама.
- **SwiftData:** версионированная схема (`SchemaV1` → `SchemaV2`: размер парного видео в кэше, лёгкая миграция; `SpacelyMigrationPlan`), плоские модели без связей, перечисления хранятся строками / битовыми масками. Модели внутренние, наружу хранилища (`ScanCacheStore`, `QueueStore`, `HistoryStore` — `ModelActor`) отдают доменные типы. Настройки пачки хранятся JSON-ом. **Один `ModelContainer` на процесс** (см. «Технические риски»).
- **Настройки пользователя** (`UserSettings` в `SpacelyCore`): пресет, режим сохранения, кодек, геолокация, Live Photo, исключения. Общие для всех фич через `@Shared(.userSettings)` (swift-sharing из TCA) — JSON в `Application Support/UserSettings.json`, в тестах и `-SpacelyMock` — в памяти. Чтение терпимо к отсутствующим и неизвестным значениям; исключения хранятся списком **отключённых** причин (новая причина включена по умолчанию). Обзор и список подписаны на `$settings.publisher` и пересчитывают суммы вне главного потока; новое значение передаётся в действии — `@Shared` уведомляет до записи.
- **Кодек не входит в пресет:** HEVC / H.264 — отдельный выбор (значение по умолчанию — в настройках), сохраняется при смене пресета; `CompressionSettings.preset` его не учитывает.
- **Интерфейс по макетам, системные компоненты:** фирменное — акцентный цвет (`AccentColor`) и мягкая подложка `accentSoft`, цифра экономии `SavingsAmount` (SF Pro Rounded, `.numericText()`), `StorageBar`, `CategoryCard`, `ProgressRing`; кнопки — `.borderedProminent` / `.bordered`, на iOS 26 — Liquid Glass. Нижняя панель списка — `safeAreaBar` на iOS 26, материал `.bar` раньше. Крупный Dynamic Type: сетка → список, карточки — в одну колонку, нижняя панель — вертикально.
- **Список категории:** при открытии ничего не выбрано — файлы выбирает пользователь касанием; рекомендуемые (без действующих исключений) отличаются только фильтром и суммой «Можно освободить», пропущенные тоже можно выбрать, файлы с `QueueRestriction` — нельзя. Новые данные сканера убирают из выбора пропавшие и несжимаемые файлы, но ничего не добавляют. «Сравнить» — в контекстном меню.
- **Не больше 10 файлов за раз** (`CompressionRules.maxBatchSize`): нижняя панель «Выбрано N из 10» (пусто — «Можно выбрать до 10 файлов»); когда выбор заполнен, невыбранные затемняются, касание по ним не выбирает файл — вибрация `.warning`, объявление VoiceOver и подсказка «Не больше 10 файлов за раз» на 3 с. Кнопка в тулбаре добирает выбор рекомендуемыми среди видимых в порядке сортировки (в фильтре «Пропущенные» — всеми видимыми): «Выбрать все», если помещаются все, иначе «Выбрать 10»; при заполненном выборе — «Снять выбор» (снимает всё). `PhotosPicker` — `maxSelectionCount: 10`, маршрут `compress/<категория>` берёт 10 самых крупных рекомендуемых. Очередь не принимает пачку больше 10 (`CompressionQueueError.tooManyFiles`); прерванная пачка, созданная до лимита, продолжается как есть.
- **iPad:** боковая панель — `List(selection:)` (обзор), средняя колонка — список или настройки, правая — шторка сжатия (рядом со списком, её файлы следуют за выбором: `AppFeature.State.syncCompressionSetupWithBrowser`; своя кнопка «Сжать» списка прячется через `isCompressionPanelVisible`, чтобы ↩ не двоилась) или сравнение. Уже 1100 pt — две колонки, боковая панель по кнопке. Прогресс и результат — form sheet.
- **Доступ к галерее решает обзор:** нет ответа → `AppFeature` показывает онбординг, ограниченный → баннер с «Открыть Настройки» и `presentLimitedLibraryPicker`, отказ → заглушка. При возврате из фона доступ перепроверяется; ограниченный ↔ полный → `LibraryScannerClient.rescan`.
- **Сплэш и переход к первому экрану** ([макет](https://claude.ai/artifact/DTqQYB3ebeBqvz9GqVi77r#page-dcb81aee8d83)): системный экран запуска (`UILaunchScreen`: цвет `LaunchBackground` #0A7D70 / тёмный #063A34 и знак `LaunchMark` 132 pt) один в один повторяет первый кадр SwiftUI-сплэша (`LaunchSplash` в `DesignSystem`). Куда уходить, решает `AppFeature.State.splash`: ждёт, пока обзор проверит доступ, затем `.revealing(.overview)` — фон сжимается в карточку «Можно освободить», или `.revealing(.onboarding)` — в круг иллюстрации первой страницы; ссылка на другой экран или цель за пределами экрана (iPad в портрете — боковая панель спрятана) → сплэш просто растворяется, как и с «Уменьшением движения» (250 мс). Запуск с `-SpacelyRoute` — без сплэша. Онбординг для этого — слой поверх интерфейса в `AppView`, а не `fullScreenCover`: модальное окно UIKit всегда выше сплэша. Рамки целей меряет UIKit (`convert(_:to: nil)`), а не `.global`: на iOS 17 внутри `TabView(.page)` `.global` отсчитывается от страницы.
- **Виджеты домашнего экрана** (расширение `SpacelyWidgets`, `App/Widgets`; в спецификации — кандидат после MVP, сделано на этапе 8): один виджет «Можно освободить» — маленький (знак, «≈ X», `StorageBar`, «Свободно N») и средний (то же слева, справа — действия с иконки: «Видео», «Скриншоты», «Фото» с суммой и «Выбрать вручную»). Только домашний экран: экран блокировки, «Пункты управления» и Live Activity — позже. Галерею виджет не сканирует (лимит памяти расширения, кэш SwiftData в контейнере приложения): обзор после итога сканера и при отсутствии доступа отдаёт `WidgetSnapshot` клиенту `WidgetSnapshotClient`, живая реализация (модуль `WidgetData`) пишет JSON в общий контейнер App Group и вызывает `WidgetCenter.reloadAllTimelines` — только если снимок изменился (тот же — не чаще раза в час, ради даты). Свободное место виджет читает сам (`DeviceStorage.current()`), таймлайн обновляется раз в час; снимок старше недели подписан «Данные на 10 нояб.». Касания — ссылки `AppLink` (`SpacelyCore`), те же, что у быстрых действий: строка — свой `Link`, остальное — `widgetURL` обзора. В расширении нет TCA: `SpacelyCore`, `DesignSystem`, `WidgetData`. Фирменный цвет — общий каталог `App/Shared/Brand.xcassets`; в виджете `.tint` и `Color.accentColor` не берут `NSAccentColorName`, поэтому `Color.brand` задаётся явно. App Group — `group.<bundle id>` (`Constants.appGroup`): build setting `SPACELY_APP_GROUP` → `App/AppGroup.entitlements` и ключ `SpacelyAppGroup` в Info.plist обоих таргетов. В режиме моков снимок тоже пишется — суммы моков видны на домашнем экране симулятора.
- **Превью и хранилище — клиенты зависимостей:** `ThumbnailClient` (`CGImage`, живой — `PHCachingImageManager`, в моках — однотонные «снимки» из палитры макетов), `DeviceStorageClient` (объём и `volumeAvailableCapacityForImportantUsage`), `CompressionHistoryClient` («Сэкономлено за всё время»).
- **Логи — unified log (`os.Logger`), без сторонних библиотек и без отправки куда-либо:** подсистема `Spacely` и категории объявлены в одном месте — `Logger+Spacely.swift` в `SpacelyCore` (им пользуется и виджет), `print` и свой `Logger(subsystem:)` запрещает линтер (`no_print`, `logger_outside_spacely_core`). Логгер — не зависимость TCA: проверять в тестах нечего, а клиент добавил бы шаблонный код в каждый редьюсер. Вехи — `notice` (только он и выше сохраняются на диск и попадают в sysdiagnose), ошибки — через `Error.logSummary` (тип и case своих ошибок, домен и коды системных — без описаний с путями к файлам), идентификаторы ассетов — `.private(mask: .hash)`. stdout остаётся каналом инструментов: дамп `state` и `--log-actions`. Читать — `scripts/sim.sh oslog`, на устройстве — Console.app, фильтр `subsystem:Spacely`.
- **Меню отладки** (`DebugMenuFeature`): только в Debug-сборке — встряской (`UIWindow.motionEnded` в `App/Sources/ShakeGesture.swift` → `AppFeature.Action.deviceShaken`) или ссылкой `spacely://debug`. В `AppFeature` это отдельное `@Presents debugMenu`, а не `Destination`: меню открывается поверх любого экрана, в том числе шторки прогресса или настройки сжатия, и не закрывает её (поверх шторки его показывает сама шторка, иначе — общий `.sheet` корня). Маршрут, как и любой другой, закрывает меню. Показывает версию с номером сборки и идентификатор бандла (`BuildInfoClient` в `SpacelyCore`) и remote config: источник значений, ошибку загрузки, «Загрузить заново», «Сбросить переопределения», список параметров с поиском и экран параметра (значения из всех источников, переопределение по типу: сегменты для `Bool`, поле для строк и чисел, редактор JSON с ошибкой раскодирования); маршруты `debug/remote-config` и `debug/remote-config?key=<имя>`; остальное, что знает `BuildInfo` (конфигурация, коммит, ветка, незакоммиченные изменения, дата, Xcode, SDK, минимальная iOS), из меню убрано как лишнее. Коммит, ветку и дату пишет `scripts/build-stamp.sh` в `BuildStamp.plist` бандла на каждой сборке (фаза «Build stamp»); у таргета `Spacely` песочница скриптов выключена — git читает весь `.git`.
- **Remote config — Firebase Remote Config** (`firebase-ios-sdk` 12.19.x: 13.x требует Xcode 26.2; только продукт `FirebaseRemoteConfig`, без Analytics — без A/B-тестов, условия по версии, стране, языку и проценту работают). Firebase линкует только Core-модуль `RemoteConfigStore`; фичи и `SpacelyCore` о нём не знают. Слои:
  - `SpacelyCore`: параметр — `RemoteConfigKey<Value>` (имя в консоли и значение по умолчанию), все параметры — свойства одной структуры `RemoteConfigKeys` (меню отладки находит их через `Mirror`, забыть параметр нельзя). Значение — `RemoteConfigConvertible`: `Bool`, `String`, `Int`, `Double` и `Codable`-типы через `RemoteConfigCodable` (JSON). Значения хранятся текстом, как в Firebase, и раскодируются при чтении: переопределение → значение с сервера → значение по умолчанию; текст неверного типа пропускается (опечатка в консоли не роняет приложение, в лог — `error`). `RemoteConfigSnapshot` — тексты, переопределения, источник (`defaults`, `cache`, `server`), ошибка загрузки; `RemoteConfigClient` — снимок, поток изменений, `refresh(force:)`, переопределения.
  - Чтение в фичах — `@SharedReader(.remoteConfig(\.demoLimit))`: ключ swift-sharing (`RemoteConfigReaderKey`) следит за загрузкой и переопределениями, значение меняется сразу. В эффектах — `remoteConfig.snapshot()[\.demoLimit]`. Core-модули получают значения через `init`, а не клиента.
  - `RemoteConfigStore` (один на процесс, `AppDependencies`): последние активированные значения зеркалятся в `Application Support/RemoteConfig/Activated.json` — Firebase читает свой кэш асинхронно, а первый кадр уже должен их видеть. Новые значения применяются сразу после загрузки; то, что не должно меняться посреди процесса, запоминает значение в начале. Загрузка — при запуске (`AppFeature.task`) и возвращении из фона; минимальный интервал Firebase — 12 ч в Release, 0 в Debug.
  - Переопределения — только Debug (`allowsOverrides`): меню отладки (`Overrides.json`, переживают перезапуск) и `-SpacelyRemoteConfig '{"demo_limit": 3}'` (`scripts/sim.sh run --config demo_limit=3`, только на этот запуск, сильнее сохранённых). В моках (`-SpacelyMock`) Firebase не используется: значения по умолчанию и переопределения в памяти.
  - `GoogleService-Info.plist` кладётся в `App/Resources/` (подхватывается маской ресурсов); без него Firebase не конфигурируется, приложение работает на значениях по умолчанию и переопределениях. `FirebaseApp.configure()` — в `SpacelyApp.init`, до конца запуска; у таргета приложения `-ObjC`, иначе Remote Config не регистрируется.
  - Параметры `demo_*` (по одному каждого типа) ни на что не влияют — заменить настоящими.

## Структура репозитория

```
Spacely/
├── CLAUDE.md                       # инструкции для Claude Code
├── .claude/skills/                 # проектные скилы: simulator, new-feature
├── .claude/settings.json           # разрешения и Stop-хук линтера (.claude/hooks/)
├── .swift-format
├── .swiftlint.yml                  # правила линтера (scripts/lint.sh)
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
│   ├── Resources/                  # Assets (AppIcon, экран запуска), Localizable.xcstrings, PrivacyInfo.xcprivacy
│   ├── Shared/Brand.xcassets       # AccentColor — общий для приложения и виджетов
│   ├── AppGroup.entitlements       # App Group из SPACELY_APP_GROUP — у приложения и виджетов
│   ├── Widgets/{Sources,Resources} # расширение виджетов SpacelyWidgets (WidgetKit)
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
| Core | `SpacelyCore` | Доменные типы (медиа, категории), пресеты из спецификации, `CompressionSettings`, `SaveMode`, `UserSettings` (`@Shared`), оценка экономии, клиенты зависимостей с `testValue` / `previewValue` | swift-dependencies, swift-sharing |
| Core | `Persistence` | SwiftData-модели: кэш сканера, очередь, история сжатых `localIdentifier`, статистика | `SpacelyCore` |
| Core | `PhotoLibrary` | PhotoKit: авторизация, выборки, загрузка оригинала из iCloud (`PhotoKitOriginalLoader`: парное видео Live Photo, композиция замедленного видео → `VideoTimeline`), `FileSizeProvider` (KVC `fileSize` + запасная оценка) | `SpacelyCore` |
| Core | `LibraryScanner` | Сканирование с кэшем, инкрементальные обновления, признак «уже сжато» | `SpacelyCore`, `Persistence`, `PhotoLibrary` |
| Core | `PhotoCompressor` | ImageIO, HEIC, масштаб, EXIF, цветовой профиль | `SpacelyCore` |
| Core | `VideoCompressor` | `AVAssetReader` + `AVAssetWriter`, HEVC / H.264, HDR, звук | `SpacelyCore` |
| Core | `LibraryWriter` | Создание ассета, перенос метаданных, пакетное удаление (`PhotoKitLibraryWriter`) | `SpacelyCore` |
| Core | `CompressionQueue` | `actor`-очередь, возобновление, фоновая работа (`SystemQueueActivity`), перегрев (`ThermalMonitor`), пара Live Photo (`LivePhotoCompressor`), кадры для сравнения (`ComparisonRenderer`) | `SpacelyCore`, `Persistence` |
| Core | `RemoteConfigStore` | Firebase Remote Config: `RemoteConfigStore` (зеркало активированных значений, переопределения Debug-сборки), `FirebaseRemoteConfigFetcher`, живой `RemoteConfigClient` | `SpacelyCore`, swift-dependencies, Firebase |
| Core | `WidgetData` | Снимок сумм для виджетов в общем контейнере App Group (`WidgetSnapshotStore`), живой `WidgetSnapshotClient` (запись и перезагрузка таймлайнов), что показать по снимку (`SavingsWidgetContent`) | `SpacelyCore` |
| UI | `DesignSystem` | `accentSoft`, карточки, цифра экономии, индикатор хранилища, карточки категорий, баннер, кольцо прогресса, превью, отметка выбора | — |
| Фича | `OnboardingFeature` | Онбординг, запрос доступа, заглушка при отказе | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `OverviewFeature` | Обзор: хранилище, «Можно освободить ≈ X», категории, баннер ограниченного доступа, `PhotosPicker` | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `MediaBrowserFeature` | Сетка медиа, бейджи, сортировка, фильтры, выбор, контекстное меню | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `CompressionSetupFeature` | Шторка: пресеты, «Дополнительно», «Заменить / Копия», прогноз | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `CompressionRunFeature` | Прогресс и результат, удаление оригиналов, инструкция про «Недавно удалённые» | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `ComparisonFeature` | Сравнение до/после, зум | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `SettingsFeature` | Значения по умолчанию, геолокация, исключения, статистика | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `DebugMenuFeature` | Меню отладки (Debug-сборка, встряска): информация о сборке, remote config и переопределения | `DesignSystem`, `SpacelyCore`, TCA |
| Фича | `AppFeature` | Корневой редьюсер: навигация между фичами, `AppRoute`, deep links, `AppView` (стек / три колонки) | все фичи, `DesignSystem`, `SpacelyCore`, TCA |
| Тесты | `TestSupport` | Хелперы тестов, фикстуры, общий SwiftData-контейнер `TestContainer` (фейковые данные для превью — `MediaItem.previewLibrary` и `previewValue` клиентов в `SpacelyCore`) | `SpacelyCore`, `Persistence` |
| App | `Spacely` | `@main`, аргументы запуска, composition root (`AppDependencies`), `ModelContainer`, отладочный мост | все модули |
| App | `SpacelyWidgets` | Расширение WidgetKit: виджет «Можно освободить» (маленький и средний) | `SpacelyCore`, `DesignSystem`, `WidgetData` |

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
| Фейковые данные | `--mock` → `-SpacelyMock YES` → `previewValue` всех клиентов (только Debug); `--access limited\|denied\|notDetermined` — баннер, заглушка, онбординг |
| Лог действий | `--log-actions` → `_printChanges()`; stdout приложения пишется в файл (`scripts/sim.sh log`) |
| Логи | `Logger.<категория>` (`SpacelyCore`) → unified log → `scripts/sim.sh oslog [-c queue] [-f]` |
| Текущее состояние | `scripts/sim.sh state` — Darwin-уведомление → `customDump(AppFeature.State)` (только Debug) |
| Скриншот | `scripts/sim.sh shot <имя>` → `.build/screenshots/` |
| Меню отладки | `scripts/sim.sh shake` (Darwin-уведомление `com.apple.UIKit.SimulatorShake`, как Device → Shake) или маршрут `debug`; только Debug |
| Remote config | `--config demo_limit=3` → `-SpacelyRemoteConfig` (переопределение на запуск); маршрут `debug/remote-config[?key=<имя>]`; `scripts/sim.sh oslog -c RemoteConfig` |
| Калибровка прогноза | `scripts/sim.sh calibrate [photo\|video]` → `.build/calibration/*.md` (файлы из `Fixtures/`) |
| Нажатия и сценарии | XCUITest в `App/UITests` + `scripts/sim.sh uitest` (схема `SpacelyUITests`); элементы — по `accessibilityIdentifier("<экран>.<элемент>")` |
| Язык | `--lang de` → `-AppleLanguages (de)`; без флага — язык симулятора или выбранный в настройках; строки без перевода печатает `scripts/sim.sh build` |
| Настоящая галерея | `scripts/sim.sh integration [-o 17.0]` — доступ через `allow-photos`, тесты `SpacelyIntegrationTests` в процессе приложения, затем `LibraryDeletionUITests` удаляет созданные файлы одним диалогом |
| iPad / iOS 17 | `-d "iPad Pro 13-inch (M4)"`, `-o 17.0`; альбомная ориентация — `IPadUITests` (`XCUIDevice.shared.orientation`) |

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

- [x] `CompressionQueue` как `actor`, состояние в SwiftData (`QueueStore`: пачки, задачи, `resetInterruptedJobs`, `latestBatch`); история — `HistoryStore`; клиент для фич — `CompressionQueueClient` (`previewValue` — очередь в памяти)
- [x] Тестам с SwiftData вне `Persistence` нужен общий контейнер: `TestContainer` перенесён в `TestSupport` (сделано на этапе 2)
- [x] Зависимости очереди — через `init` (`CompressionQueue.Services`), как у сканера; живые реализации (`PhotoCompressor`, `VideoCompressor`, `PhotoKitOriginalLoader`, `PhotoKitLibraryWriter`, `DiskSpaceProvider.live`, `ThermalMonitor.live`, `SystemQueueActivity`) — в `AppDependencies`. Отдельный `MediaCompressorClient` не понадобился: фичи видят только очередь
- [x] Порядок обработки файла: `loadOriginal(allowsDownload: false)` → при `downloadRequired` проверка места с загрузкой и повтор с загрузкой → проверка места → сжатие → удаление копии оригинала → `save` → запись в историю; оригиналы удаляет `deleteOriginals()` одним диалогом (экран результата вызывает его сам в режиме «Заменить»)
- [x] Live Photo при «Сохранять Live Photo» и замедленное видео очередь не берёт — `MediaItem.queueRestriction` (с выключенной настройкой Live Photo сжимается в статичное фото). Снято на этапе 7
- [x] Видео — по одному, фото — до 4 параллельно; место резервируется за файлом в работе, без накопления временных файлов; при запуске очередь чистит `CompressionWorkspace.defaultDirectory`
- [x] Созданный ассет записывается в `HistoryStore` сразу после `save`, сканер перечитывает историю по `HistoryStore.changes()` (один экземпляр на процесс) — результат сразу «Уже сжато»
- [x] Возобновление после прерывания (`.paused(.interrupted)`), баннер «Сжатие прервано: готово N из M» с «Продолжить» на обзоре (заготовка); задача, успевшая записаться в галерею, восстанавливается по истории
- [x] Ошибка одного файла не останавливает очередь; список неудач с причиной и «Повторить» (`retryFailed`) на экране прогресса (заготовка)
- [x] Пауза при `thermalState` `.serious` / `.critical`, продолжение — когда остынет
- [x] Фон: `beginBackgroundTask` на iOS 17–25, `BGContinuedProcessingTask` под `#available(iOS 26, *)` (системный индикатор «Готово N из M»); `isIdleTimerDisabled` на время сжатия; подсказка «Не закрывайте приложение» на iOS ниже 26
- [ ] На устройстве: `BGContinuedProcessingTask` после сворачивания (индикатор, остановка из системного интерфейса), ~30 с `beginBackgroundTask` на iOS 17–25, перегрев (Xcode → Devices → Condition «Thermal State»)

**Готово, когда:** очередь переживает сворачивание, выгрузку из памяти и перегрев без потери готовых файлов.

**Проверено 16.11.2026:** 217 юнит-тестов на iOS 26.0 и 17.0 (15 — очередь на фейках: пачка целиком, ошибка одного файла и «Повторить», лимиты 1 видео / 4 фото, загрузка из iCloud после проверки места, ожидание места, перегрев, конец времени в фоне, перезапуск с восстановлением записанного файла, отмена, удаление оригиналов, пропуск Live Photo / замедленных / GIF; сканер помечает результат по сигналу истории); интеграционный тест очереди на настоящей галерее (iOS 26.0 и 17.0): фото и видео сжаты, записаны с датой оригинала, история заполнена, временных файлов нет. UI-тест `CompressionQueueUITests` (iOS 26.0, 16 видео): приложение завершено посреди пачки → баннер «Сжатие прервано: готово 0 из 16» → «Продолжить» → сжато 16 из 16, экономия ≈ 182 МБ при прогнозе ≈ 169 МБ → оригиналы удалены одним диалогом; на обзоре сжатые копии помечены «Уже сжато». Неявных импортов нет. Попутно: `MediaFixtures.video` больше не зависает, если `AVAssetWriter` упал; `scripts/sim.sh media` импортирует файлы из `~/Desktop` (копирует их вне репозитория).

### Этап 6. Интерфейс

Экраны и компоненты делаются по [макетам](https://claude.ai/artifact/C1eEggQ9KaNrgsQ4KXYkGG#page-dcb81aee8d83).

- [x] `DesignSystem`: акцентный цвет (тёмная тема, высокий контраст — `AccentColor` в каталоге приложения) и `accentSoft`, цифра экономии `SavingsAmount` с `.contentTransition(.numericText())` (с «Уменьшением движения» — плавная смена), `StorageBar`, `CategoryCard`, `InfoBanner`, `ProgressRing`, `MediaThumbnail`, `SelectionIndicator`; `.sensoryFeedback(.success)` по завершении сжатия
- [x] Онбординг из трёх страниц (что делает приложение, оригиналы под контролем и «всё на устройстве», запрос доступа) и состояния доступа
- [x] Обзор по макету: «Можно освободить ≈ X», индикатор хранилища, карточки категорий («Крупные видео» — отдельной карточкой, если есть), прогресс сканера, карточка очереди с «Сжатие прервано» и «Продолжить»; «Выбрать вручную» → `PhotosPicker` (`photoLibrary: .shared()`) → шторка по `localIdentifier`
- [x] Настройки пользователя (пресет, режим, кодек, геолокация, Live Photo, исключения) → `LibrarySummary` на обзоре и в списке пересчитываются сразу
- [x] Ограниченный доступ: баннер, «Открыть Настройки», `presentLimitedLibraryPicker`; отказ — заглушка с «Открыть Настройки»; после смены доступа — `LibraryScannerClient.rescan`
- [x] Сетка медиа: превью через `PHCachingImageManager`, бейджи «1,2 ГБ → ≈ 180 МБ» и причины пропуска, сортировка (экономия, размер, дата), фильтры (все, рекомендуемые, пропущенные), «Выбрать все», нижняя панель «Выбрано N · ≈ X освободится»
- [x] Колонки сетки: «•••» → «Колонки» (3, 4, 5), выбор хранится в `UserSettings.browserColumns` и не пересчитывает прогнозы (`ignoringLayout`); после смены сетка прокручивается в начало (прежнее смещение в пунктах попадало на другие файлы); в 4–5 колонок бейдж короче — «≈ −X» или значок причины пропуска. На iPad список — в средней колонке `NavigationSplitView`, она всегда compact: колонки те же (ветка адаптивной сетки для regular-ширины сейчас не используется, выбор там уменьшает превью пропорционально)
- [x] Шторка настроек сжатия: пресеты с прогнозом каждого, «Рекомендуем», «Дополнительно» (кодек, разрешение, частота кадров, битрейт — доля исходного или Мбит/с, звук, качество HEIC, длинная сторона, геолокация, Live Photo, «Сбросить») с живым прогнозом, «Заменить / Копия» с пояснением про «Фото iCloud», предупреждения (HDR → SDR в H.264, RAW, правки, пропускаемые Live Photo / замедленные, не найденные при ручном выборе)
- [x] Прогресс: кольцо «N из M», «Осталось ≈ X мин» (по скорости с начала или продолжения), файлы в работе с превью и шагом (загрузка из iCloud, сжатие, сохранение), «Сжатые файлы легче на ≈ X», пауза и «Продолжить», «Остановить» с подтверждением; результат: «Сэкономлено X» с анимацией, неудачи с «Повторить», «Удалить оригиналы» (копия и отказ в диалоге), «Место освободится не сразу» с пошаговой инструкцией и «Открыть „Фото“»
- [x] Настройки: «Сэкономлено за всё время», значения по умолчанию, «Файлы и приватность», «Не выбирать автоматически» (все причины исключения)
- [x] iPad: три колонки (уже 1100 pt — две), `GridItem(.adaptive)`, ⌘A / ↩ / Esc, hover, контекстное меню («Выбрать», «Сравнить»), шторка сжатия в правой колонке, выбор в боковой панели через `List(selection:)`
- [x] Показ онбординга по статусу доступа к галерее
- [ ] «Исключить из сканирования» (контекстное меню): нужна модель ручных исключений — новая версия схемы `SchemaV2`
- [ ] «Показать в Фото» (контекстное меню): публичного API, чтобы открыть конкретный файл в «Фото», нет — решить, нужен ли пункт
- [ ] На устройстве: `PhotosPicker` и `presentLimitedLibraryPicker` при ограниченном доступе, смена доступа в «Настройках» → пересканирование, VoiceOver на сетке и прогрессе
- [x] `ModelContainer.spacely()` создаётся в `App` один раз и передаётся живым реализациям клиентов (сделано на этапе 2, `AppDependencies`)

**Готово, когда:** основной сценарий «Освободить место» проходит целиком на iPhone и iPad.

**Проверено 16.11.2026:** 243 юнит-теста на iOS 26.0 и 17.0 (новые — обзор: доступ, онбординг, хранилище, пересчёт при смене настроек, пересканирование после расширения доступа; список: выбор по умолчанию, «Выбрать все», фильтр, сортировка, настройки; шторка: ручной выбор, пресеты, пропуски и предупреждения; прогресс: «Осталось ≈»; настройки; навигация iPad). UI-тесты `NavigationUITests` (iOS 26.0 и 17.0, моки): обзор → «Видео» → «Сжать» → шторка → прогресс → результат с «Повторить» и «Недавно удалёнными» → «Готово»; онбординг при первом запуске; баннер ограниченного доступа и заглушка отказа; смена пресета в настройках меняет «Можно освободить». `IPadUITests` (iPad Pro 13″, альбомная): шторка в правой колонке следует за выбором. Вручную: тёмная тема, accessibility-шрифт (список вместо сетки), живые превью настоящей галереи симулятора.

**Проверено 17.11.2026** (доделки после прошлой проверки): 245 юнит-тестов на iOS 26.0 и 17.0 (новые — iPad: переход к другой категории или в настройки закрывает шторку сжатия прежнего списка; бейдж показывает самую содержательную причину — «Уже сжато» важнее «Не стоит сжимать»); `NavigationUITests` и `IPadUITests` проходят. Вручную на iOS 26.0 и 17.0: нижняя панель списка на accessibility-шрифте — кнопка «Сжать» под подписью во всю ширину. Попутно: фикстура видео (`MediaFixtures.video`) на iOS 17 зависала примерно в половине запусков — `AVAssetWriter` ради чередования держал видеодорожку неготовой, пока не получит звук, а цикл ждал только видео; теперь пишется готовая дорожка (5 из 5 прогонов `VideoCompressor` на iOS 17). Боевой `Transcoder` не затронут: он подаёт дорожки через `requestMediaDataWhenReady` независимо.

### Этап 7. Live Photo и сравнение до/после

- [x] Live Photo: сжатие кадра и парного видео, сохранение парой (`LivePhotoCompressor`, `SaveRequest.pairedVideoURL`); парное видео в `MediaItem.fileSize` / `pairedVideoSize` и в прогнозе; `QueueRestriction.livePhoto` снят; кэш — `SchemaV2`
- [x] Замедленное видео: композиция «Фото» → `VideoTimeline` → `VideoCompressor` собирает её из копии файла (звук перекодируется, частота кадров ограничивается по файлу); `QueueRestriction.slowMotion` снят, в шторке — предупреждение
- [x] Сравнение до/после: фото целиком или кадр фрагмента видео 3 с вокруг выбранного момента, ползунок, зум до 100%, двойное касание; iPhone — экран в стеке, iPad — правая колонка
- [ ] На устройстве: Live Photo с iPhone (HEIC, HDR, 48 Мп) остаётся Live Photo после сжатия; калибровка прогноза парного видео (`livePhotoVideo…` в `CompressionTuning`); замедленное 120/240 кадр/с — участок замедления и звук как в «Фото»; Live Photo из iCloud
- [ ] Сравнение: воспроизведение фрагмента видео (в макете — кнопка ▶︎); открытие из экрана результата (сжатый файл против оригинала в режиме «Копия»)

**Проверено 17.11.2026:** 265 юнит-тестов на iOS 26.0 и 17.0 (новые — очередь: пара Live Photo, статичное фото без «Сохранять Live Photo», правило 90% для пары, композиция замедленного видео; прогноз Live Photo; сканер считает парное видео; описание композиции «Фото»; `VideoCompressor` собирает композицию с замедленным участком (5 с, 180 кадров из 240) и переносит метаданные Live Photo; `PhotoCompressor` переносит `MakerApple` «17»; сравнение: поиск файла у сканера, перезагрузка кадра по шкале, ошибка и «Повторить»). 15 интеграционных тестов на настоящей галерее (iOS 26.0 и 17.0): синтетическая пара фикстур становится Live Photo, загрузчик отдаёт кадр и видео байт в байт, очередь сжимает Live Photo парой — результат остаётся Live Photo (`playbackStyle == .livePhoto`, `IMG_0102.HEIC` + `IMG_0102.MOV`); кадры сравнения для фото (с EXIF-поворотом) и видео. UI-тест `ComparisonUITests` (iOS 26.0 и 17.0): контекстное меню → сравнение → разделитель → зум. Миграция `SchemaV1 → SchemaV2` на симуляторах: на iOS 26 — история со вчера сохранилась; на iOS 17 — хранилище V1, собранное скриптом, открылось, история цела, кэш пересобран. Вручную: сравнение настоящего снимка галереи симулятора (36 → 16 Мп), iPad в альбомной ориентации. Попутно: генератор видео-фикстур переписан на `requestMediaDataWhenReady` — с тремя дорожками (видео, звук, момент кадра) цикл опроса зависал через раз.

### Этап 8. Полировка и релиз

- [x] Выбор в списке — только вручную, не больше 10 файлов за раз (см. «Принятые решения»): юнит-тесты списка, шторки и очереди, UI-тест `NavigationUITests.testSelectionIsLimitedToTenFiles`
- [ ] Доступность: Dynamic Type до accessibility-размеров (сетка → список), VoiceOver, «Уменьшение движения», контраст ≥ 4,5:1
- [x] Локализация на английский, испанский, немецкий, французский и упрощённый китайский (каталоги модулей, виджет, `InfoPlist.xcstrings`), plural-варианты счётчиков файлов; выбор языка в настройках, виджет на выбранном языке
- [ ] Вычитка переводов носителями: названия разделов «Фото» в инструкции про «Недавно удалённые» (немецкий «Sonstige», испанский «Eliminado») сверить с системой
- [ ] Технические причины ошибок (`CompressionError.invalidResult("…")`, `LibraryError.loadFailed("…")` и др.) — по-русски на всех языках: их показывает экран результата после переведённого начала («Ошибка кодирования: …»)
- [ ] Длина строк на всех языках (немецкий длиннее всех): iPhone SE, крупный Dynamic Type, виджет (в средней колонке «Bildschirmfotos» обрезается)
- [x] Иконка из макета: светлый, тёмный и тонированный варианты — PNG 1024 в `AppIcon.appiconset`, рисует `scripts/app-icon.sh` из SVG макета; iOS 26 сам накладывает на неё эффект стекла
- [x] Сплэш и анимация перехода по макету (см. «Принятые решения»): экран запуска + `LaunchSplash` (знак `SpacelyMark` сжимается, фон уходит в карточку «Можно освободить» или в иллюстрацию онбординга, содержимое поднимается на 12 pt с шагом 60 мс, весь переход ≈ 0,9 с); знак экрана запуска рисует `scripts/app-icon.sh`

**Проверено 17.11.2026 (сплэш):** 274 юнит-теста на iOS 26.0 и 17.0 (новые — `AppFeature`: сплэш ждёт проверки доступа и уходит в обзор, при первом запуске ждёт онбординга, растворяется при ссылке на другой экран, маршрут — без сплэша). UI-тесты: `NavigationUITests` (iOS 26.0 и 17.0: сплэш → обзор, первый запуск: сплэш → онбординг → обзор, маршрут без сплэша), `IPadUITests.testLaunchSplashGivesWayToSidebar`, `PhotoLibraryUITests` на настоящем PhotoKit. По кадрам записи экрана (`simctl io recordVideo`): iPhone на iOS 26 и 17 — обзор и онбординг, тёмная тема, «Уменьшение движения», iPad в альбомной (в карточку боковой панели) и в портретной (растворение) ориентации.
- [x] Анализ галереи на обзоре: пока сумм нет (первое сканирование, пересканирование после смены доступа), вместо «Можно освободить» — «Анализируем галерею» (`LibraryAnalysisView`: знак `AnalyzingMark` «сжимает» фото, `ScanProgressBar`, «Просмотрено N из M»), у категорий — мерцающие заглушки той же высоты (`CategoryCard(isLoading:)`, `.shimmering()`). Суммы по неполным данным не считаются: итог появляется один раз, одним переходом (заглушка гаснет за 0,15 с, данные проявляются следом), а не растёт с каждой пачкой. Если суммы уже есть (кэш на экране, устаревший токен) — остаются, под ними прогресс. Проверено 17.11.2026: юнит-тесты обзора на iOS 26.0 и 17.0 (анализ до конца сканирования, снова анализ после сброса кэша, суммы при устаревшем токене), `NavigationUITests` и `IPadUITests`; по записи экрана — iPhone в светлой и тёмной теме, боковая панель iPad в альбомной ориентации
- [x] Быстрые действия на иконке (см. «Принятые решения»): категории с обзора и «Выбрать вручную» (маршрут `pick` — обзор и `PhotosPicker`, без доступа к галерее не открывается). Проверено 17.11.2026: юнит-тесты `AppFeature` и обзора (маршрут `pick`, ссылка не закрывает онбординг, выбор без доступа закрывается); `QuickActionsUITests` на iOS 26.0 и 17.0 — ссылки всех четырёх пунктов меню, запуск с иконки при восстановленной сессии сцены (онбординг поверх «Видео» → доступ → список), «Выбрать вручную» в работающем приложении закрывает список и открывает выбор фото; разовыми прогонами — все четыре действия в работающем приложении и «Выбрать вручную» при запуске с иконки (выбор фото открывается сразу поверх сплэша), на iPad в портретной ориентации выбор фото открывается и при скрытой боковой панели. Попутно: при запуске сразу в список сплэш визуально уходил, но не покидал состояние — `completion` последней анимации ждал проявления обзора, лежащего под списком вне окна; теперь конец перехода отсчитывается по времени (`NavigationUITests` со сплэшем проходят на iOS 26.0 и 17.0)
- [x] Виджеты домашнего экрана (см. «Принятые решения»): маленький и средний «Можно освободить», действия — ссылки быстрых действий. Проверено 18.11.2026: юнит-тесты на iOS 26.0 — `SpacelyCore` (снимок из `LibrarySummary`, чтение с неизвестными полями), `WidgetData` (запись снимка, перезагрузка только при изменении или раз в час, отмена, устаревший снимок, состояния без доступа), обзор (снимок только после итога сканера, при отказе и отзыве доступа), `AppRouteTests` (ссылки `AppLink` → маршруты); `WidgetsUITests` на iOS 26.0 — средний виджет из галереи SpringBoard с суммами моков, «Видео» открывает список, сумма — обзор (один прогон целиком; следующие падали на удалении виджета по таймауту событий симулятора). По скриншотам: светлая и тёмная тема, «Нет доступа к фото», первый запуск, фирменный цвет, суммы не обрезаются
- [ ] Виджеты: `WidgetsUITests` и юнит-тесты на iOS 17.0, iPad; на устройстве — App Group с Personal Team (в симуляторе работает), обновление числа после сжатия. Позже — фоновое обновление снимка (`BGAppRefreshTask`), экран блокировки, «Пункты управления», Live Activity
- [ ] Иконка для Liquid Glass (Icon Composer, `.icon` со слоями) — если стандартного эффекта стекла станет мало
- [x] Логирование (см. «Принятые решения»): общие категории в `SpacelyCore`, `print` заменены, вехи очереди и сканера — `notice`, правила линтера, `scripts/sim.sh oslog`. Проверено 18.11.2026: `ErrorLogSummaryTests`, тесты `SpacelyCore` и `AppFeature` на iOS 26.0; неизвестный маршрут при запуске виден в `oslog` один раз (раньше `LaunchOptions` разбирались при каждом обращении)
- [ ] Логирование, позже: `OSSignposter` для сканирования и шагов сжатия (Instruments на устройстве); MetricKit — отчёты о сбоях и зависаниях прошлых запусков; «Отправить диагностику» в настройках (`OSLogStore(scope: .currentProcessIdentifier)` — только текущий запуск) — сверить с анкетой «Данные не собираются»
- [x] Меню отладки (см. «Принятые решения»): встряска в Debug-сборке, информация о сборке. Проверено 18.11.2026: юнит-тесты `BuildInfoTests` (`SpacelyCore`), `DebugMenuFeature`, `AppFeature` (встряска поверх шторки, повторная встряска, ссылка закрывает меню, маршрут `debug`) на iOS 26.0 и 17.0; UI-тест `DebugMenuUITests` (встряска на обзоре и поверх шторки прогресса) на iOS 26.0 и 17.0; iPad Pro 13″ — вручную
- [x] Remote config на Firebase (см. «Принятые решения»): типизированные параметры (`Bool`, `String`, `Int`, `Double`, `Codable`), чтение через `@SharedReader`, переопределения в меню отладки и аргументом запуска. Проверено 19.11.2026: юнит-тесты `RemoteConfigTests` (`SpacelyCore`), `RemoteConfigStoreTests`, `DebugMenuFeature`, `AppFeature` (маршруты) на iOS 26.0 и 17.0; UI-тест `RemoteConfigUITests` на iOS 26.0 и 17.0; запрос к Firebase с фиктивным `GoogleService-Info.plist` — ошибка «API key not valid» доходит до меню и лога (с настоящим проектом Firebase не проверено)
- [ ] Remote config: `GoogleService-Info.plist` настоящего проекта Firebase (после выбора bundle ID); заменить параметры `demo_*` настоящими; сверить анкету приватности (пункт ниже) с тем, что Firebase передаёт при загрузке, — идентификатор установки Firebase (раздел «Data disclosure» документации Firebase)
- [ ] Меню отладки, позже: в TestFlight-сборке (сейчас только Debug); сброс кэша сканера и настроек, моки и доступ к галерее без перезапуска, просмотр `OSLogStore`
- [ ] Privacy Manifest, анкета приватности «Данные не собираются»
- [ ] TestFlight

## Подпись и Team ID

Для своего устройства в `Signing.local.xcconfig` задана Personal Team. Платного Team ID пока нет — на этапах 0–7 это не мешает.

- **Симулятор** — подпись не нужна.
- **Своё устройство** — можно использовать Personal Team (бесплатный Apple ID в Xcode); профиль действует 7 дней.
- **TestFlight и App Store** — нужен платный Apple Developer Program.

`DEVELOPMENT_TEAM` задаётся в `Configurations/Signing.local.xcconfig` (вне git), который подключается из `Base.xcconfig` через необязательный `#include?`. Без этого файла проект генерируется и собирается для симулятора. Команду, выбранную во вкладке Signing в Xcode, `tuist generate` сбрасывает — менять её нужно в этом файле.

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
| Приложение выгружено между записью в галерею и сохранением статуса задачи | Запись в историю — сразу после `save`; при запуске задача с записью в истории считается готовой. Остаётся окно между `performChanges` и записью в историю (миллисекунды): повтор создаст дубль |
| `BGContinuedProcessingTask` и `beginBackgroundTask` в симуляторе не проверить честно | Логика паузы и продолжения — юнит-тестами на `FakeActivity`; поведение системы — на устройстве (этап 5, последний пункт) |
| Кастомный этап миграции SwiftData: удаление в `didMigrate` на iOS 17 не срабатывает (проверено на симуляторе 17.0 при переходе на `SchemaV2`) | Миграции — лёгкие; данные, которые нужно пересобрать (кэш сканера), сбрасывает их владелец: новая `ChangeTokenStorage.cacheFormatVersion` → сканирование с нуля. Миграцию проверять на хранилище предыдущей версии на iOS 17 |
| «Фото» не соберут Live Photo из сжатой пары, если в файлах не совпадут идентификаторы | Компрессоры переносят `MakerApple` «17» и метаданные видео; интеграционный тест очереди проверяет, что результат — Live Photo. На устройстве — с настоящими Live Photo (этап 7) |
| Обновления TCA ломают API (например, 2.0) | Версия зафиксирована в `Package.resolved`, обновление — отдельной задачей с прогоном всех тестов. Трейт `ComposableArchitecture2Deprecations` заранее помечает API, которого не будет в 2.0; после обновления 1.x — проход с `ComposableArchitecture2DeprecationOverloads` (ловит больше, но замедляет сборку) |

## Открытые вопросы

- [ ] Bundle ID (сейчас временный `app.spacely.Spacely` в `Constants.bundleId`; ещё упоминается в `scripts/sim.sh` и `App/Sources/DebugBridge.swift`)
- [ ] Team ID (до этапа 8)
- [ ] Фирменный цвет: бирюзово-зелёный или другой (сейчас — временный `AccentColor`, интерфейс сделан по макетам на нём)
- [ ] Режим сохранения по умолчанию: «Заменить» или «Копия» (временно «Заменить» — `SaveMode.default`)
- [ ] Точные значения пресетов — по итогам калибровки на этапе 3
- [ ] Сравнение до/после в MVP или в версии 1.1 (сделано на этапе 7 — можно оставить в MVP)
- [ ] Обычные HEIC 12 Мп с iPhone при «Сбалансированно» (качество 0,7, без уменьшения) теряют лишь ~13% (калибровка, один снимок iPhone X) — ниже порога 20%, такие фото по умолчанию не выбираются; 24 и 48 Мп уменьшаются до 12 Мп и экономят ~50%. Подтвердить на свежих iPhone и решить: снижать качество фото в пресете, уменьшать до меньшей стороны или принять, что 12 Мп HEIC почти не сжимаются (спецификация: «обычные HEIC с iPhone сжимаются умеренно»)
- [ ] Режим «Копия»: оригиналы остаются и снова выбираются по умолчанию (уже сжатыми помечаются только результаты). Исключать оригиналы, у которых в истории есть сжатая копия?
- [ ] «Оптимизация хранилища» iCloud: у таких файлов на устройстве только уменьшенная копия, и сжатие освобождает место в iCloud, а не на iPhone. Сейчас сканер считает полный размер оригинала. Публичного API, чтобы узнать, есть ли оригинал на устройстве, нет (недокументированный KVC `locallyAvailable` у `PHAssetResource`) — показывать ли такие файлы отдельно и честно ли включать их в «Можно освободить»
