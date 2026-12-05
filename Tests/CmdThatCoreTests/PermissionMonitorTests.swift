import Testing
@testable import CmdThatCore

@Suite struct PermissionMonitorTests {
    @Test func firstRunWaitsThenStartsOnGrantWithoutRelaunch() {
        var m = PermissionMonitor(trustedAtLaunch: false)
        #expect(m.poll(trusted: false, tapRunning: false) == [])
        #expect(m.poll(trusted: false, tapRunning: false) == [])
        // The user grants Accessibility in System Settings.
        #expect(m.poll(trusted: true, tapRunning: false) == [.resetWatchers, .startTap])
        #expect(m.poll(trusted: true, tapRunning: true) == [])
    }

    @Test func tapThatFailedToStartIsRetried() {
        var m = PermissionMonitor(trustedAtLaunch: false)
        _ = m.poll(trusted: true, tapRunning: false)
        #expect(m.poll(trusted: true, tapRunning: false) == [.startTap])
    }

    @Test func alreadyTrustedAtLaunchDoesNotRebuildWatchers() {
        var m = PermissionMonitor(trustedAtLaunch: true)
        #expect(m.poll(trusted: true, tapRunning: true) == [])
        #expect(m.poll(trusted: true, tapRunning: false) == [.startTap])
    }

    @Test func revokeThenRegrantRebuildsAndRevivesTheTap() {
        var m = PermissionMonitor(trustedAtLaunch: true)
        #expect(m.poll(trusted: false, tapRunning: false) == [])
        #expect(m.wasTrusted == false)
        #expect(m.poll(trusted: true, tapRunning: false) == [.resetWatchers, .startTap])
    }
}
