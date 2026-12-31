import Foundation

extension UserDefaults {
    /// A setting that is on until it's switched off needs a default other than
    /// `bool(forKey:)`'s. The same as the one given to its `@AppStorage`.
    func bool(forKey key: String, default fallback: Bool) -> Bool {
        object(forKey: key) == nil ? fallback : bool(forKey: key)
    }
}
