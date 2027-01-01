import Foundation

struct LCAppGridOrder {
    let hidden: Bool
    let defaults: UserDefaults
    let canWrite: Bool

    private var key: String {
        hidden ? "LCHiddenAppGridOrder" : "LCAppGridOrder"
    }

    // Distinguish separate installations of the same bundle.
    static func identifier(bundleID: String, relativePath: String) -> String {
        "\(bundleID):\(relativePath)"
    }

    func restore<T>(_ apps: [T], id: (T) -> String) -> [T] {
        let saved = defaults.stringArray(forKey: key)
        let legacy = !hidden && defaults.string(forKey: "LCAppSortType") == "custom"
            ? defaults.stringArray(forKey: "LCCustomSortOrder") : nil
        let result = (legacy ?? saved).map { arrange(apps, id: id, order: $0) } ?? apps
        if canWrite {
            let identifiers = result.map(id)
            if identifiers != saved { defaults.set(identifiers, forKey: key) }
        }
        return result
    }

    // Other instances and the share extension may see only a subset of the grid.
    func save(_ identifiers: [String]) {
        guard canWrite else { return }
        defaults.set(identifiers, forKey: key)
        // Keep an older Ultimate installation from restoring stale order after a drag.
        if !hidden && defaults.string(forKey: "LCAppSortType") == "custom" {
            defaults.set(identifiers, forKey: "LCCustomSortOrder")
        }
    }

    private func arrange<T>(_ apps: [T], id: (T) -> String, order: [String]) -> [T] {
        var remaining = Dictionary(grouping: apps, by: id)
        var result = order.flatMap { remaining.removeValue(forKey: $0) ?? [] }
        result.append(contentsOf: apps.filter { remaining[id($0)] != nil })
        return result
    }
}
