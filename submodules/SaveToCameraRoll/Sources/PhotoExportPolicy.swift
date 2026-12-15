/// Swiftgram's external share policy applies to the whole paid container,
/// including a full rendition. Decoding the attachment conveys no export right.
struct PhotoExportPolicy {
    let protected: Bool
    let hasTimer: Bool
    let ephemeral: Bool
    let expired: Bool
    let paid: Bool
    let invoice: Bool

    var allowsExport: Bool {
        return !protected && !hasTimer && !ephemeral && !expired && !paid && !invoice
    }
}
