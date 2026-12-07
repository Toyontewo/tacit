import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Only active while the overlay is showing, so ⌘↩ works normally in other apps otherwise.
    static let assistNow = Self("assistNow", initial: .init(.return, modifiers: [.command]))
    static let toggleOverlay = Self("toggleOverlay", initial: .init(.o, modifiers: [.control, .option, .command]))
    static let startStopCall = Self("startStopCall", initial: .init(.s, modifiers: [.control, .option, .command]))
    static let focusAsk = Self("focusAsk", initial: .init(.a, modifiers: [.control, .option, .command]))
}
