import AuthenticationServices
import Foundation

/// Safari can finish a session on its XPC reply queue. The framework handler
/// must be callable there, before any main-actor isolation check is made.
enum WebLoginCallback {
  nonisolated static func make(
    _ complete: @escaping @MainActor @Sendable (URL?, Bool) -> Void
  ) -> @Sendable (URL?, (any Error)?) -> Void {
    { @Sendable url, error in
      let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
      Task { @MainActor in complete(url, cancelled) }
    }
  }
}
