import Foundation

/// Pass 93, A8: what is written over his stored history. `try?` around an encoder turns a failure (one infinite number is
/// enough) into nil, and nil over the old value erases it. This keeps the old value and says so in the background log.
enum KeptData {
    static func encode<Value: Encodable>(_ value: Value, else old: Data?, what: String, encoder: JSONEncoder = JSONEncoder()) -> Data? {
        do { return try encoder.encode(value) } catch {
            let words = error.localizedDescription
            Task { @MainActor in BackgroundLog.shared.note("\(what) couldn't be saved; the earlier version is kept (\(words))") }
            return old
        }
    }
}
