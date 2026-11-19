---
name: new-feature
description: Add a new module to Spacely — a TCA feature screen (reducer + view + tests, wired into AppFeature navigation and routes) or a Core module, following the project's Tuist and TCA conventions. Use when a new screen, feature module or Core module is needed, or when wiring an existing feature into navigation.
---

# Новый модуль Spacely

## Фича (экран на TCA)

1. **Tuist.** Добавь case в `Module` (`Tuist/ProjectDescriptionHelpers/Module.swift`): слой `.feature`,
   зависимости как у остальных фич (`SpacelyCore`, `DesignSystem`, `ComposableArchitecture`).
   Фичи не зависят друг от друга — о фичах знает только `AppFeature` (его зависимости собираются автоматически).
2. **Файлы** в `Modules/Features/<Name>Feature/`:
   - `Sources/<Name>Feature.swift` — `@Reducer public struct`, `@ObservableState public struct State: Equatable, Sendable`,
     `public enum Action: Sendable` с вложенным `@CasePathable public enum Delegate: Sendable`.
   - `Sources/<Name>View.swift` — `public struct <Name>View: View { let store: StoreOf<…> }` + `#Preview`.
   - `Sources/Bundle+Module.swift` — скопируй из соседней фичи (`LocalizedStringResource(…, bundle: .module)`).
   - `Resources/Localizable.xcstrings` — `{"sourceLanguage": "ru", "strings": {}, "version": "1.0"}`.
   - `Tests/<Name>FeatureTests.swift` — Swift Testing + `TestStore`, `@MainActor struct`.
3. **Навигация** в `Modules/Features/AppFeature/Sources/`:
   - экран «вглубь» → case в `AppFeature.Path`, модальный → в `AppFeature.Destination`;
   - обработка `delegate`-действий фичи в `AppFeature.body`;
   - отрисовка в `PathView` или модификатор `.sheet/.fullScreenCover` в `AppView`;
   - маршрут в `AppRoute` + `State.apply(_:)` + тесты (см. скил `simulator`, раздел «Добавить маршрут»).
4. **Проверка:** `scripts/sim.sh test <Name>Feature`, `scripts/sim.sh test AppFeature`,
   `scripts/sim.sh run -r <маршрут> --mock` + `shot` на iPhone и iPad, `tuist inspect dependencies --only implicit`,
   в конце — `scripts/lint.sh --fix`.

### Правила TCA в проекте

- Переходы между экранами решает только `AppFeature`; фича сообщает о намерении через `.delegate(…)`.
- Закрытие себя — `@Dependency(\.dismiss)`; в эффектах захватывай явно: `.run { [dismiss] _ in await dismiss() }`
  (редьюсеры публичные и не `Sendable`, захват `self` не компилируется в Swift 6).
- `StackState` не поддерживает литерал массива: `StackState([.screen(…)])`.
- Соответствия `Path.State`/`Destination.State` делай расширениями (`extension AppFeature.Path.State: Equatable, Sendable { }`),
  `@Reducer(state: .equatable)` устарел.
- Не включай `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` в TCA-модулях: `@Reducer` перестаёт компилироваться.
- API — то, что останется в TCA 2.0 (трейт `ComposableArchitecture2Deprecations` в `Tuist/Package.swift` предупреждает
  об остальном; предупреждение исправляй, а не оставляй):
  - скоуп без `state:` — `store.scope(\.child, action: \.child)`, в редьюсере `Scope(\.child, action: \.child) { … }`;
  - шторки и алерты — от `PresentationState`: `$store.scope(\.$destination, action: \.destination)`,
    `.alert($store.scope(\.$alert, action: \.alert))`;
  - последовательная работа — внутри одного `.run`, а не `.concatenate`; отменить другой эффект там же —
    `Task.cancel(id: CancelID.x)`; `.map` у эффектов не используй;
  - реакция на изменение поля — `BindingReducer().onChange(of: \.x) { oldValue, state in …; return .none }`
    (`state` — `inout`), без вложенного `Reduce`;
  - анимация из View — `withAnimation(.default) { _ = store.send(.x) }`, из эффекта — `await send(.x, animation: …)`;
  - не вызывай `store.send` из кода, который срабатывает синхронно, пока редьюсер обрабатывает действие
    (наблюдатель состояния, сеттер `Binding`, вызванный изменением состояния): TCA пишет «Sent '…' while an action
    was being processed», в 2.0 это станет падением.
- Сервисы — только через клиентов из `SpacelyCore` (`@DependencyClient`), с `testValue` и `previewValue`;
  живые реализации подставляются в `App/Sources/AppDependencies.swift`.
- Аналитика — `@Dependency(\.analytics)`; событие объявляется фабрикой в `SpacelyCore`
  (`Analytics/AnalyticsEvent+<область>.swift`, параметры — из `AnalyticsParameter+Vocabulary.swift`) и пишется из эффекта,
  когда факт состоялся: `.run { [analytics] _ in analytics.log(.событие(…)) }`. Экраны (`screen_view`) и переходы
  считает `AppFeature`, фича их не пишет. Тест события — `$0.analytics = recorder.client` с `AnalyticsRecorder`
  из `TestSupport`.
- Всем интерактивным элементам — `accessibilityIdentifier("<экран>.<элемент>")` для UI-тестов.
- Строки — по-русски прямо в коде: `Text("…", bundle: .module)`; каталог заполнит `scripts/sim.sh build`.

## Core-модуль

Case в `Module` со слоем `.core`, папки `Modules/Core/<Name>/{Sources,Tests}`. Без SwiftUI и TCA.
Интерфейс для фич — клиент зависимости в `SpacelyCore`; модуль даёт его живую реализацию
(`extension <Client> { public static func live(…) -> Self }`), а `App` подключает её в `AppDependencies.prepare`.
Аналитику Core-модуль получает как `AnalyticsClient` через `init` (не `@Dependency`) и пишет события рядом с вехами
`Logger.<категория>.notice`.
