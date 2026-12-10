import Foundation

/// A user rule that gives a running app a custom icon when its arguments or environment contain `match`.
public struct IconRule: Equatable {
    public let match: String
    public let icon: String

    public init(match: String, icon: String) {
        self.match = match
        self.icon = icon
    }

    /// Rules from the `iconRules` defaults value: an array of `{match, icon}` dictionaries.
    /// Entries missing either key, or with an empty `match`, are skipped.
    public static func parse(_ value: Any?) -> [IconRule] {
        (value as? [[String: Any]] ?? []).compactMap { dict in
            guard let match = dict["match"] as? String, !match.isEmpty,
                  let icon = dict["icon"] as? String else { return nil }
            return IconRule(match: match, icon: icon)
        }
    }

    /// The icon path of the first rule whose `match` appears in one of `strings`.
    public static func icon(for strings: [String], rules: [IconRule]) -> String? {
        rules.first { rule in strings.contains { $0.contains(rule.match) } }?.icon
    }

    /// The arguments and environment in a `KERN_PROCARGS2` buffer: argc (Int32), the exec path,
    /// NUL padding, then NUL-terminated arguments followed by `NAME=value` environment entries.
    /// The environment matters: Firefox started from its profile picker has no `--profile`
    /// argument, only `XRE_PROFILE_PATH`.
    public static func strings(fromProcArgs data: [UInt8]) -> [String] {
        guard data.count > 4 else { return [] }
        var i = 4
        while i < data.count, data[i] != 0 { i += 1 } // exec path
        return data[i...].split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    }
}
