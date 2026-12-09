/// App removals survive a restart. Window removals belong to the current run.
public struct RemovedItems: Codable, Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public let pid: Int32
        public let title: String
        public let bundleID: String?
    }

    public struct RowApp: Equatable, Sendable {
        public let appIndex: Int
        public let windowIndices: [Int]
    }

    public private(set) var apps: [String: String] = [:]
    public private(set) var windows: [UInt32: Window] = [:]

    private enum CodingKeys: String, CodingKey {
        case apps
    }

    public init() {}

    public func isRemoved(app bundleID: String?) -> Bool {
        bundleID.flatMap { apps[$0] } != nil
    }

    public func isRemoved(window id: UInt32) -> Bool {
        windows[id] != nil
    }

    public mutating func toggleApp(bundleID: String, name: String) {
        if isRemoved(app: bundleID) {
            restoreApp(bundleID: bundleID)
        } else {
            apps[bundleID] = name
        }
    }

    public mutating func toggleWindow(id: UInt32, pid: Int32, title: String, bundleID: String? = nil) {
        if isRemoved(window: id) {
            restoreWindow(id: id)
        } else {
            windows[id] = Window(pid: pid, title: title, bundleID: bundleID)
        }
    }

    public mutating func restoreApp(bundleID: String) {
        apps[bundleID] = nil
        windows = windows.filter { $0.value.bundleID != bundleID }
    }

    public mutating func restoreWindow(id: UInt32) {
        windows[id] = nil
    }

    public mutating func restoreAll() {
        self = RemovedItems()
    }

    public mutating func pruneWindows(keeping ids: Set<UInt32>) {
        windows = windows.filter { ids.contains($0.key) }
    }

    /// Splits an MRU snapshot into rows, preserving indices into the original snapshot.
    public func split(_ apps: [(bundleID: String?, windowIDs: [UInt32])]) -> (top: [RowApp], bottom: [RowApp]) {
        var top: [RowApp] = []
        var bottom: [RowApp] = []
        for (appIndex, app) in apps.enumerated() {
            if isRemoved(app: app.bundleID) {
                bottom.append(RowApp(appIndex: appIndex, windowIndices: Array(app.windowIDs.indices)))
                continue
            }
            let visible = app.windowIDs.indices.filter { !isRemoved(window: app.windowIDs[$0]) }
            let removed = app.windowIDs.indices.filter { isRemoved(window: app.windowIDs[$0]) }
            top.append(RowApp(appIndex: appIndex, windowIndices: visible))
            if !removed.isEmpty { bottom.append(RowApp(appIndex: appIndex, windowIndices: removed)) }
        }
        return (top, bottom)
    }
}
