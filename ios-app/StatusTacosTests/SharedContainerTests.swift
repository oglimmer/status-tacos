import Foundation
import Testing
@testable import StatusTacos

struct SharedContainerTests {
    @Test func widgetLinkGivesTheMonitorBack() {
        #expect(SharedContainer.monitorID(from: SharedContainer.monitorURL(id: 7)) == 7)
        #expect(SharedContainer.monitorID(from: URL(string: "de.oglimmer.statustacos:/oauth/callback?code=x")!) == nil)
        #expect(SharedContainer.monitorID(from: URL(string: "https://example.com/widget/monitor/7")!) == nil)
    }
}
