import Foundation

/// Who the next call is with and what I know going in. Filled in the New Call window,
/// used once when the call starts, then saved with the call.
struct PreCallSetup: Equatable {
    var contact = ""
    var company = ""
    var brief = ""

    var isEmpty: Bool { trimmed(contact) == nil && trimmed(company) == nil && trimmed(brief) == nil }
    var contactName: String? { trimmed(contact) }
    var companyName: String? { trimmed(company) }
    var briefText: String? { trimmed(brief) }

    private func trimmed(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
