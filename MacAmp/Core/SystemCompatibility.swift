import AppKit
import SwiftUI
import os

// What macOS 12 lacks: Task.sleep(for:), OSAllocatedUnfairLock and some SwiftUI came with macOS 13 and 14

extension Task where Success == Never, Failure == Never {
    static func sleep(seconds: TimeInterval) async throws {
        try await sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }
}

final class UnfairLock<State>: @unchecked Sendable {
    private var state: State
    private let lock = os_unfair_lock_t.allocate(capacity: 1)

    init(initialState: State) {
        state = initialState
        lock.initialize(to: os_unfair_lock())
    }

    deinit { lock.deallocate() }

    func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return try body(&state)
    }

    /// Never waits (the audio thread uses it): nil when the lock is taken
    @discardableResult
    func withLockIfAvailable<R>(_ body: (inout State) throws -> R) rethrows -> R? {
        guard os_unfair_lock_trylock(lock) else { return nil }
        defer { os_unfair_lock_unlock(lock) }
        return try body(&state)
    }
}

extension URL {
    /// An address from a playlist, a server, a plug-in or the user. Before macOS 14 URL(string:) gives nil for a space,
    /// Cyrillic, a lone % or a second #; they are percent-encoded here, what is encoded already stays.
    /// shortcut: a non-Latin host name isn't turned into punycode, add that if someone needs such a server on macOS 12-13
    init?(text: String, relativeTo base: URL? = nil) {
        if let url = URL(string: text, relativeTo: base) {
            self = url
            return
        }
        if #available(macOS 14, *) { return nil }
        guard !text.isEmpty,
              var encoded = text.replacingOccurrences(of: "%(?![0-9A-Fa-f]{2})", with: "%25", options: .regularExpression)
                .addingPercentEncoding(withAllowedCharacters: Self.addressCharacters) else { return nil }
        if let fragment = encoded.firstIndex(of: "#").map(encoded.index(after:)) {
            encoded = encoded[..<fragment] + encoded[fragment...].replacingOccurrences(of: "#", with: "%23")
        }
        guard let url = URL(string: encoded, relativeTo: base), url.host?.contains(" ") != true else { return nil }
        self = url
    }

    private static let addressCharacters = CharacterSet(charactersIn: "%#[]").union(.urlQueryAllowed)
}

extension NSView {
    /// SwiftUI on macOS 12 has no sizeThatFits for AppKit views: it stretches one unless these priorities are required
    func keepIntrinsicSize() {
        for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            setContentHuggingPriority(.required, for: axis)
            setContentCompressionResistancePriority(.required, for: axis)
        }
    }
}

extension View {
    @ViewBuilder func repeatsWhileHeld() -> some View {
        if #available(macOS 14, *) { buttonRepeatBehavior(.enabled) } else { self }
    }

    @ViewBuilder func bouncesOnlyWhenScrollable() -> some View {
        if #available(macOS 13.3, *) { scrollBounceBehavior(.basedOnSize) } else { self }
    }

    @ViewBuilder func hidesScrollBackground() -> some View {
        if #available(macOS 13, *) { scrollContentBackground(.hidden) } else { self }
    }
}
