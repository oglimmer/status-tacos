import Foundation
import Testing
@testable import StatusTacos

struct SharedContainerTests {
    @Test func widgetLinkGivesTheMonitorBack() {
        #expect(SharedContainer.monitorID(from: SharedContainer.monitorURL(id: 7)) == 7)
        #expect(SharedContainer.monitorID(from: URL(string: "de.oglimmer.statustacos:/oauth/callback?code=x")!) == nil)
        #expect(SharedContainer.monitorID(from: URL(string: "https://example.com/widget/monitor/7")!) == nil)
    }

    @MainActor
    @Test func watchTakesThePhoneSignInAndKeepsItsOwnTokens() throws {
        let suite = "WatchContextTests"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let phone = AppSettings(defaults: defaults)
        phone.serverURL = URL(string: "https://tacos.example.com")!
        let phoneTokens = TokenSet(accessToken: "a", refreshToken: "phone", idToken: nil, expiresAt: .distantFuture)
        let sent = WatchContext(settings: phone, tokens: phoneTokens)
        let received = try #require(WatchContext(applicationContext: sent.applicationContext))
        #expect(received == sent)

        let watchSettings = AppSettings(defaults: try #require(UserDefaults(suiteName: suite + ".watch")))
        defer { defaults.removePersistentDomain(forName: suite + ".watch") }
        let store = MemoryTokenStore(nil)
        let auth = AuthStore(settings: watchSettings, tokenStore: store)

        // Signed out: takes the server and the tokens.
        received.apply(settings: watchSettings, auth: auth)
        #expect(auth.phase == .signedIn)
        #expect(watchSettings.serverURL == phone.serverURL)
        #expect(store.load()?.refreshToken == "phone")

        // Signed in: keeps its own renewed tokens.
        store.save(TokenSet(accessToken: "b", refreshToken: "watch", idToken: nil, expiresAt: .distantFuture))
        received.apply(settings: watchSettings, auth: auth)
        #expect(store.load()?.refreshToken == "watch")

        // The phone signed out.
        WatchContext(settings: phone, tokens: nil).apply(settings: watchSettings, auth: auth)
        #expect(auth.phase == .signedOut)
        #expect(store.load() == nil)
        #expect(WatchContext(applicationContext: [:]) == nil)
    }
}
