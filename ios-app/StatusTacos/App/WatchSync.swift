import WatchConnectivity

/// Gives the server and the sign-in of this app to the Apple Watch app.
/// Both use the same refresh token, so Keycloak must not revoke used refresh tokens for this client.
@MainActor
final class WatchSync: NSObject, WCSessionDelegate {
    static let shared = WatchSync()

    private var context: WatchContext?

    /// Call after sign-in, after sign-out and when the app comes to the front.
    func send(_ settings: AppSettings) {
        guard WCSession.isSupported() else { return }
        context = WatchContext(settings: settings, tokens: KeychainTokenStore().load())
        let session = WCSession.default
        if session.delegate == nil {
            session.delegate = self
            session.activate()
        } else {
            flush()
        }
    }

    private func flush() {
        let session = WCSession.default
        guard let context, session.activationState == .activated, session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext(context.applicationContext)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.flush() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The user paired another watch.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.flush() }
    }
}
