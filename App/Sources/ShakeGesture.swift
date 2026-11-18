#if DEBUG
    import UIKit

    /// Shaking the device opens the debug menu. In the Simulator: Device → Shake (⌃⌘Z) or `scripts/sim.sh shake`.
    ///
    /// SwiftUI creates the window itself, so the override is an extension of `UIWindow`: a shake goes from the first
    /// responder up the responder chain and reaches the key window whatever screen is open. Debug builds only.
    extension UIWindow {
        override open func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
            let options = LaunchOptions.current
            if motion == .motionShake, !options.isTestHost, !options.deletionCheck {
                SpacelyApp.store.send(.deviceShaken)
            }
            super.motionEnded(motion, with: event)
        }
    }
#endif
