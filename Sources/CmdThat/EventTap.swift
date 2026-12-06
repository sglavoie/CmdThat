import AppKit
import CmdThatCore
import Synchronization
import os

private let tapLog = Logger(subsystem: "com.sglavoie.cmdthat", category: "tap")

/// Session state shared between the event-tap thread and the main thread.
final class TapState: SessionStore, Sendable {
    private let word = Atomic<UInt64>(0)
    private let pins = Atomic<UInt16>(0)

    var current: SessionWord { SessionWord(raw: word.load(ordering: .acquiring)) }

    var pinnedSlots: UInt16 { pins.load(ordering: .acquiring) }

    /// Set by the main thread whenever the pins change.
    func setPinnedSlots(_ slots: UInt16) { pins.store(slots, ordering: .releasing) }

    /// Starts a new session (only the tap thread begins sessions).
    func begin(_ mode: SessionMode) -> SessionWord {
        let next = current.next(mode)
        word.store(next.raw, ordering: .releasing)
        return next
    }

    @discardableResult
    func end(_ session: SessionWord) -> Bool {
        word.compareExchange(expected: session.raw, desired: session.ended.raw, ordering: .acquiringAndReleasing).exchanged
    }
}

/// A session-level CGEventTap on its own thread. Decisions are made by `TapRouter`; the callback
/// does nothing else, so macOS has no reason to time the tap out.
final class EventTap {
    private let state: TapState
    private let deliver: (TapEvent) -> Void
    private var tap: CFMachPort?
    private let runLoop = Mutex<CFRunLoop?>(nil)
    private var router = TapRouter() // tap thread only

    var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    init(state: TapState, deliver: @escaping (TapEvent) -> Void) {
        self.state = state
        self.deliver = deliver
    }

    /// Creates and starts the tap, or revives it. Fails without Accessibility permission.
    func start() -> Bool {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            if CGEvent.tapIsEnabled(tap: tap) { return true }
            stop() // e.g. permission was revoked and granted again: the old port is dead
        }
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let thread = Thread { [weak self] in
            self?.runLoop.withLock { $0 = CFRunLoopGetCurrent() }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()
        }
        thread.name = "CmdThat.EventTap"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
        runLoop.withLock { loop in
            if let loop { CFRunLoopStop(loop) }
            loop = nil
        }
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        let kind: TapInput.Kind
        switch type {
        case .keyDown: kind = .keyDown
        case .keyUp: kind = .keyUp
        case .flagsChanged: kind = .flagsChanged
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        default:
            return pass
        }
        let flags = event.flags
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let alt = flags.contains(.maskAlternate)
        let command = flags.contains(.maskCommand)
        // Characters are only needed for alt+key and cmd+key presses; skip the NSEvent conversion otherwise.
        let characters = (kind == .keyDown && (alt || command)) ? NSEvent(cgEvent: event)?.charactersIgnoringModifiers : nil
        let input = TapInput(
            kind: kind, keyCode: keyCode, alt: alt, shift: flags.contains(.maskShift),
            command: command, control: flags.contains(.maskControl),
            characters: characters, isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        )
        let decision = router.route(input, store: state)
        if let e = decision.event {
            tapLog.debug("\(String(describing: kind), privacy: .public) code=\(keyCode) alt=\(alt) repeat=\(input.isRepeat) -> \(String(describing: e), privacy: .public)")
            deliver(e)
        }
        return decision.swallow ? nil : pass
    }
}

private func eventTapCallback(_: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    return Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
}
