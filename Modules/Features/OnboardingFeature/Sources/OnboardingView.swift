import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct OnboardingView: View {
    @Bindable
    var store: StoreOf<OnboardingFeature>
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    public init(store: StoreOf<OnboardingFeature>) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $store.page.animation(reduceMotion ? nil : .default)) {
                ForEach(OnboardingFeature.Page.allCases, id: \.self) { page in
                    ScrollView {
                        PageContent(page: page)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 32)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .tag(page)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            PageDots(current: store.page)
                .padding(.vertical, 20)
                .launchRevealContent(step: 2)

            Group {
                if store.page == .access {
                    Button {
                        store.send(.continueButtonTapped)
                    } label: {
                        Text("Разрешить доступ к фото", bundle: .module)
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("onboarding.continue")
                } else {
                    Button {
                        store.send(.nextButtonTapped, animation: reduceMotion ? nil : .default)
                    } label: {
                        Text("Продолжить", bundle: .module)
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("onboarding.next")
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(store.isRequestingAccess)
            .keyboardShortcut(.defaultAction)
            .padding(.horizontal, 24)
            .launchRevealContent(step: 2)

            Text("Можно выбрать отдельные фото — тогда приложение увидит только их", bundle: .module)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .opacity(store.page == .access ? 1 : 0)
                .accessibilityHidden(store.page != .access)
        }
    }
}

private struct PageContent: View {
    let page: OnboardingFeature.Page

    var body: some View {
        VStack(spacing: 28) {
            Illustration(page: page)
            VStack(spacing: 12) {
                title
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                message
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .launchRevealContent(step: 1)
            if page != .intro {
                privacyNote
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var title: Text {
        switch page {
        case .intro: Text("Освободите место, не теряя воспоминаний", bundle: .module)
        case .privacy: Text("Оригиналы под вашим контролем", bundle: .module)
        case .access: Text("Нужен доступ к фото", bundle: .module)
        }
    }

    private var message: Text {
        switch page {
        case .intro:
            Text(
                "Spacely найдёт тяжёлые видео и фото и сожмёт их без заметной потери качества. Сначала покажем, сколько места освободится.",
                bundle: .module)
        case .privacy:
            Text(
                "Дата съёмки, место, избранное и альбомы переносятся в сжатую копию. Оригиналы удаляются только после вашего подтверждения.",
                bundle: .module)
        case .access:
            Text("Чтобы найти, что можно сжать, и сохранить сжатые копии в галерею.", bundle: .module)
        }
    }

    private var privacyNote: some View {
        HStack(spacing: 12) {
            IconBadge(systemImage: "lock")
            Text("Всё обрабатывается на устройстве — файлы никуда не отправляются", bundle: .module)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

/// Иллюстрация страницы: символ на круглой подложке акцентного цвета.
/// При первом запуске фон сплэша сжимается в круг первой страницы.
private struct Illustration: View {
    let page: OnboardingFeature.Page
    @ScaledMetric(relativeTo: .largeTitle)
    private var size: CGFloat = 168

    var body: some View {
        let side = min(size, 220)
        let circle = ZStack {
            Circle()
                .fill(.accentSoft)
            Image(systemName: symbol)
                .font(.system(size: side * 0.38, weight: .medium))
                .foregroundStyle(.tint)
                .symbolRenderingMode(.hierarchical)
                .launchRevealContent(step: 0)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)

        if page == .intro {
            circle.launchRevealTarget(.onboardingIllustration, cornerRadius: side / 2)
        } else {
            circle
        }
    }

    private var symbol: String {
        switch page {
        case .intro: "rectangle.compress.vertical"
        case .privacy: "checkmark.shield"
        case .access: "photo.on.rectangle.angled"
        }
    }
}

private struct PageDots: View {
    let current: OnboardingFeature.Page

    var body: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingFeature.Page.allCases, id: \.self) { page in
                Capsule()
                    .fill(page == current ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(uiColor: .systemGray4)))
                    .frame(width: page == current ? 22 : 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(
            Text("Шаг \(current.rawValue + 1) из \(OnboardingFeature.Page.allCases.count)", bundle: .module))
    }
}

#Preview {
    OnboardingView(store: Store(initialState: OnboardingFeature.State()) { OnboardingFeature() })
}
