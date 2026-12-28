import AksaraKit
import AksaraServices
import AuthenticationServices
import Foundation

@main struct WebLoginProof {
  /// Cross the same unannotated SDK callback boundary as Safari, off the UI thread.
  @MainActor static func deliver(_ url: URL?, _ error: (any Error)?) async -> (URL?, Bool) {
    await withCheckedContinuation { continuation in
      let callback = WebLoginCallback.make { reply, cancelled in
        MainActor.preconditionIsolated()
        continuation.resume(returning: (reply, cancelled))
      }
      DispatchQueue.global(qos: .userInitiated).async {
        dispatchPrecondition(condition: .notOnQueue(.main))
        let handler: ASWebAuthenticationSession.CompletionHandler = callback
        handler(url, error)
      }
    }
  }

  @MainActor static func main() async {
    let login = SessionLogin(client: String(repeating: "a", count: 32))!
    let sample = URL(string: SessionLogin.redirect + "?code=example&state=" + login.state)!
    for _ in 0..<32 {
      var attempt = LoginAttempt(login)
      let (reply, cancelled) = await deliver(sample, nil)
      precondition(!cancelled && reply == sample)
      precondition(attempt.consume(reply!) == .success("example"))
      precondition(attempt.consume(sample) == nil)
      let cancel = ASWebAuthenticationSessionError(.canceledLogin)
      let dismissed = await deliver(nil, cancel)
      precondition(dismissed.0 == nil && dismissed.1)
      let failed = await deliver(nil, URLError(.cannotConnectToHost))
      precondition(failed.0 == nil && !failed.1)
    }
    print("Passed 96 background callbacks across success, cancellation and failure. Duplicate replies rejected.")
  }
}
