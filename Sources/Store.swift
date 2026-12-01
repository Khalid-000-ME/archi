import Foundation

/// The one setting archi has. Kept in the app's own sandboxed defaults.
enum Prefs {
    private static let key = "reminderEnabled"

    static var reminderEnabled: Bool {
        get {
            // Defaults to on for a fresh install.
            if UserDefaults.standard.object(forKey: key) == nil { return true }
            return UserDefaults.standard.bool(forKey: key)
        }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

struct Task: Identifiable, Codable, Equatable {
    let id: UUID
    var text: String
    var createdAt: Date
}

/// Owns the queue and its only persisted copy: one JSON file inside the app's
/// sandbox container. No network, no shared containers, no shell.
final class Store {

    private(set) var tasks: [Task] = []

    /// Called after any change, so the view can rebuild. No Combine, no
    /// observation machinery — one closure is all this needs.
    var onChange: () -> Void = {}

    /// A second listener, for whoever cares whether the queue is empty.
    var onQueueChanged: () -> Void = {}

    static let maxTasks = 300
    static let maxLength = 200

    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Archi", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        fileURL = base.appendingPathComponent("queue.json")
        load()
    }

    // MARK: - Mutations

    /// Newest task goes on top of the queue.
    func add(_ raw: String) {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Store.maxLength))
        guard !text.isEmpty else { return }
        tasks.insert(Task(id: UUID(), text: text, createdAt: Date()), at: 0)
        if tasks.count > Store.maxTasks { tasks.removeLast(tasks.count - Store.maxTasks) }
        save()
        onChange()
        onQueueChanged()
    }

    /// Finishes the task on top of the queue — the one you most recently
    /// dropped into. Returns what it closed, so the caller can confirm it.
    @discardableResult
    func finishTop() -> Task? {
        guard let top = tasks.first else { return nil }
        finish(top.id)
        return top
    }

    func finish(_ id: UUID) {
        tasks.removeAll { $0.id == id }
        save()
        onChange()
        onQueueChanged()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        // Decoding is the only place untrusted bytes enter the app, and the
        // decoder is strict: anything malformed leaves the queue empty.
        guard let decoded = try? JSONDecoder().decode([Task].self, from: data) else { return }
        tasks = decoded
            .map { Task(id: $0.id, text: String($0.text.prefix(Store.maxLength)), createdAt: $0.createdAt) }
            .prefix(Store.maxTasks)
            .map { $0 }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tasks) else { return }
        try? data.write(to: fileURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
