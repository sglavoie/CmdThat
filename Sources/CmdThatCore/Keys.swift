/// Virtual key codes (ANSI layout positions) used by CmdThat.
public enum KeyCode {
    public static let tab: UInt16 = 48
    public static let grave: UInt16 = 50
    public static let escape: UInt16 = 53
    public static let left: UInt16 = 123
    public static let right: UInt16 = 124
    public static let down: UInt16 = 125
    public static let up: UInt16 = 126
    public static let h: UInt16 = 4
    public static let j: UInt16 = 38
    public static let k: UInt16 = 40
    public static let l: UInt16 = 37
    public static let m: UInt16 = 46
    public static let w: UInt16 = 13
    public static let q: UInt16 = 12
    public static let t: UInt16 = 17
}

/// A key press while a session (switcher or overview) is open.
public enum SessionKey: Equatable, Sendable {
    case tab(reverse: Bool)
    case grave(reverse: Bool)
    case left, right, up, down
    case escape
    /// A lowercase ASCII letter, as the current layout types it; uppercase only for the
    /// shifted letters that mean something of their own (⇧T: next tile layout).
    case letter(Character)
    case other

    public var isLetter: Bool {
        if case .letter = self { return true }
        return false
    }
}

public enum KeyMapper {
    /// Whether a key press is the grave/backtick key, by position or by the character the layout produces.
    public static func isGrave(keyCode: UInt16, characters: String?) -> Bool {
        keyCode == KeyCode.grave || characters == "`" || characters == "~"
    }

    /// Maps a key press to a session key.
    /// - Parameter characters: the characters ignoring modifiers (except shift), if known.
    public static func map(keyCode: UInt16, shift: Bool, characters: String?) -> SessionKey {
        switch keyCode {
        case KeyCode.tab: return .tab(reverse: shift)
        case KeyCode.escape: return .escape
        case KeyCode.left: return .left
        case KeyCode.right: return .right
        case KeyCode.up: return .up
        case KeyCode.down: return .down
        default: break
        }
        if isGrave(keyCode: keyCode, characters: characters) { return .grave(reverse: shift) }
        if let c = characters?.lowercased().first, c.isASCII, c.isLetter { return vimMotion(c) ?? letter(c, shift: shift) }
        switch keyCode {
        case KeyCode.h: return .left
        case KeyCode.j: return .down
        case KeyCode.k: return .up
        case KeyCode.l: return .right
        case KeyCode.m: return .letter("m")
        case KeyCode.w: return .letter("w")
        case KeyCode.q: return .letter("q")
        case KeyCode.t: return letter("t", shift: shift)
        default: return .other
        }
    }

    /// Letters whose shifted form is a command of its own.
    private static let shiftedCommands: Set<Character> = ["t"]

    private static func letter(_ c: Character, shift: Bool) -> SessionKey {
        shift && shiftedCommands.contains(c) ? .letter(Character(c.uppercased())) : .letter(c)
    }

    /// Vim motions: h/j/k/l move like ←/↓/↑/→.
    private static func vimMotion(_ c: Character) -> SessionKey? {
        switch c {
        case "h": return .left
        case "j": return .down
        case "k": return .up
        case "l": return .right
        default: return nil
        }
    }
}
