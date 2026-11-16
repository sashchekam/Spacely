import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct OnboardingView: View {
    let store: StoreOf<OnboardingFeature>

    public init(store: StoreOf<OnboardingFeature>) {
        self.store = store
    }

    public var body: some View {
        PlaceholderScreen(LocalizedStringResource("Добро пожаловать", bundle: .module), systemImage: "sparkles") {
            Button {
                store.send(.continueButtonTapped)
            } label: {
                Text("Продолжить", bundle: .module)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("onboarding.continue")
        }
    }
}

#Preview {
    OnboardingView(store: Store(initialState: OnboardingFeature.State()) { OnboardingFeature() })
}
