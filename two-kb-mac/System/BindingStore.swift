import Foundation

final class BindingStore {
    private let defaults: UserDefaults
    private let key = "bindings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Unreadable data loads as empty and stays on disk until the next save.
    func load() -> Bindings {
        guard let data = defaults.data(forKey: key),
              let bindings = try? JSONDecoder().decode(Bindings.self, from: data) else { return Bindings() }
        return bindings
    }

    func save(_ bindings: Bindings) {
        guard let data = try? JSONEncoder().encode(bindings) else { return }
        defaults.set(data, forKey: key)
    }
}
