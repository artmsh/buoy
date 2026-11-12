import Foundation

public enum StoreError: Error, LocalizedError, Equatable {
    case notFound(String)
    case invalid(String)
    case closed(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let what): "Not found: \(what)"
        case .invalid(let why): why
        case .closed(let id): "Dialog \(id) is closed"
        }
    }
}

enum Coding {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try encoder().encode(value).write(to: url, options: .atomic)
    }

    static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try decoder().decode(type, from: Data(contentsOf: url))
    }

    static func jsonFiles(in dir: URL) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

// MARK: - Read-only views handed to the model's tools

/// The model's tools receive these protocols, never the stores themselves, so
/// there is no code path from a tool call to a dialog or record mutation.
public protocol DialogReading: Sendable {
    func all() throws -> [Dialog]
    func load(_ id: String) throws -> Dialog
}

public protocol RecordReading: Sendable {
    func all() throws -> [Record]
}

// MARK: - Dialogs

public struct DialogStore: DialogReading {
    let dir: URL

    private func url(_ id: String) throws -> URL {
        guard IDs.isValid(id) else { throw StoreError.invalid("Bad dialog id") }
        return dir.appendingPathComponent(id + ".json")
    }

    /// Oldest first.
    public func all() throws -> [Dialog] {
        Coding.jsonFiles(in: dir).compactMap { try? Coding.read(Dialog.self, from: $0) }
    }

    public func load(_ id: String) throws -> Dialog {
        let url = try url(id)
        guard FileManager.default.fileExists(atPath: url.path) else { throw StoreError.notFound("dialog \(id)") }
        return try Coding.read(Dialog.self, from: url)
    }

    public func create(kind: String, title: String, seed: String? = nil, now: Date = Date()) throws -> Dialog {
        let dialog = Dialog(id: IDs.make(now), kind: kind, title: title, startedAt: now, closedAt: nil, seed: seed, messages: [])
        try Coding.write(dialog, to: url(dialog.id))
        return dialog
    }

    /// The only way a transcript grows. There is deliberately no edit or
    /// remove-message operation.
    @discardableResult
    public func append(_ message: DialogMessage, to id: String) throws -> Dialog {
        var dialog = try load(id)
        guard !dialog.isClosed else { throw StoreError.closed(id) }
        dialog.messages.append(message)
        try Coding.write(dialog, to: url(id))
        return dialog
    }

    @discardableResult
    public func close(_ id: String, now: Date = Date()) throws -> Dialog {
        var dialog = try load(id)
        if dialog.closedAt == nil {
            dialog.closedAt = now
            try Coding.write(dialog, to: url(id))
        }
        return dialog
    }

    @discardableResult
    public func retitle(_ id: String, title: String) throws -> Dialog {
        var dialog = try load(id)
        dialog.title = title
        try Coding.write(dialog, to: url(id))
        return dialog
    }

    /// User-initiated only (the app's "Delete dialog" command).
    public func delete(_ id: String) throws {
        try FileManager.default.removeItem(at: url(id))
    }
}

// MARK: - Records

public struct RecordStore: RecordReading {
    let dir: URL

    /// Oldest first.
    public func all() throws -> [Record] {
        Coding.jsonFiles(in: dir)
            .compactMap { try? Coding.read(Record.self, from: $0) }
            .sorted { $0.at < $1.at }
    }

    public func save(_ record: Record) throws {
        guard IDs.isValid(record.id) else { throw StoreError.invalid("Bad record id") }
        try Coding.write(record, to: dir.appendingPathComponent(record.id + ".json"))
    }

    public func delete(_ id: String) throws {
        guard IDs.isValid(id) else { throw StoreError.invalid("Bad record id") }
        try FileManager.default.removeItem(at: dir.appendingPathComponent(id + ".json"))
    }
}

// MARK: - Memory

public struct MemoryStore: Sendable {
    public static let maxNotes = 60
    public static let maxChars = 4000

    let dir: URL
    let logURL: URL

    public static func isValidKey(_ key: String) -> Bool {
        guard let first = key.first, key.count <= 64 else { return false }
        let allowed: (Character) -> Bool = { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-" || $0 == "_") }
        return (first.isLowercase || first.isNumber) && first.isASCII && key.allSatisfy(allowed)
    }

    private func url(_ key: String) -> URL { dir.appendingPathComponent(key + ".md") }

    public func list() -> [MemoryNote] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "md" }.compactMap { url -> MemoryNote? in
            guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return MemoryNote(key: url.deletingPathExtension().lastPathComponent, content: content, updatedAt: date)
        }.sorted { $0.key < $1.key }
    }

    public func write(key: String, content: String, actor: String, now: Date = Date()) throws {
        guard Self.isValidKey(key) else {
            throw StoreError.invalid("Key must be 1-64 chars of a-z, 0-9, '-' or '_', starting with a letter or digit")
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw StoreError.invalid("Content is empty; use memory_delete to remove a note") }
        guard trimmed.count <= Self.maxChars else {
            throw StoreError.invalid("Content is \(trimmed.count) chars; the limit is \(Self.maxChars). Condense it.")
        }
        let exists = FileManager.default.fileExists(atPath: url(key).path)
        if !exists, list().count >= Self.maxNotes {
            throw StoreError.invalid("Memory holds \(Self.maxNotes) notes already; merge or delete some first")
        }
        try Data(trimmed.utf8).write(to: url(key), options: .atomic)
        log(MemoryLogEntry(at: now, actor: actor, action: .write, key: key, chars: trimmed.count))
    }

    public func delete(key: String, actor: String, now: Date = Date()) throws {
        guard Self.isValidKey(key) else { throw StoreError.invalid("Bad key") }
        guard FileManager.default.fileExists(atPath: url(key).path) else { throw StoreError.notFound("memory note \(key)") }
        try FileManager.default.removeItem(at: url(key))
        log(MemoryLogEntry(at: now, actor: actor, action: .delete, key: key, chars: 0))
    }

    public func history() -> [MemoryLogEntry] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        let decoder = Coding.decoder()
        return text.split(separator: "\n").compactMap { try? decoder.decode(MemoryLogEntry.self, from: Data($0.utf8)) }
    }

    private func log(_ entry: MemoryLogEntry) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard var line = try? encoder.encode(entry) else { return }
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: logURL)
        }
    }
}

// MARK: - Root

public struct DataStore: Sendable {
    public let root: URL
    public let dialogs: DialogStore
    public let records: RecordStore
    public let memory: MemoryStore

    public init(root: URL) throws {
        self.root = root
        let fm = FileManager.default
        let dialogsDir = root.appendingPathComponent("dialogs", isDirectory: true)
        let recordsDir = root.appendingPathComponent("records", isDirectory: true)
        let memoryDir = root.appendingPathComponent("memory", isDirectory: true)
        for dir in [dialogsDir, recordsDir, memoryDir] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        dialogs = DialogStore(dir: dialogsDir)
        records = RecordStore(dir: recordsDir)
        memory = MemoryStore(dir: memoryDir, logURL: root.appendingPathComponent("memory-log.jsonl"))
    }

    /// `BUOY_HOME` overrides the location, for tests and throwaway runs.
    public static func defaultRoot(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let home = environment["BUOY_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: (home as NSString).expandingTildeInPath, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Buoy", isDirectory: true)
    }

    private var settingsURL: URL { root.appendingPathComponent("settings.json") }

    public func loadSettings() -> Settings {
        (try? Coding.read(Settings.self, from: settingsURL)) ?? Settings()
    }

    public func saveSettings(_ settings: Settings) throws {
        try Coding.write(settings, to: settingsURL)
    }
}
