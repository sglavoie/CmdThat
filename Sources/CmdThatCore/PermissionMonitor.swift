/// Decides what to do as Accessibility permission comes and goes while the app runs.
///
/// Granting permission takes effect without a relaunch: on the first poll that sees it, the
/// window observers are rebuilt (they failed to register without it) and the event tap starts.
public struct PermissionMonitor: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        /// Rebuild AX observers for every app.
        case resetWatchers
        /// Create or revive the event tap.
        case startTap
    }

    public private(set) var wasTrusted: Bool

    public init(trustedAtLaunch: Bool) {
        wasTrusted = trustedAtLaunch
    }

    /// Called once a second with the current state.
    public mutating func poll(trusted: Bool, tapRunning: Bool) -> [Action] {
        defer { wasTrusted = trusted }
        guard trusted else { return [] }
        var actions: [Action] = []
        if !wasTrusted { actions.append(.resetWatchers) }
        if !tapRunning { actions.append(.startTap) }
        return actions
    }
}
