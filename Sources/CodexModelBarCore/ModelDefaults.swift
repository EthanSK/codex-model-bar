import Foundation

/// Ethan: “whatever I have on by default should be the new default for the app”.
/// This release profile contains model IDs only; accounts, paths and chat choices stay local.
public struct ModelDefaults: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let hiddenModelIDs: [String]
    public let modelOrder: [String]

    public init(hiddenModelIDs: [String] = [], modelOrder: [String] = []) {
        schemaVersion = 1
        self.hiddenModelIDs = Self.publicIDs(hiddenModelIDs).sorted()
        self.modelOrder = Self.publicIDs(modelOrder)
    }

    public static func read(_ data: Data) throws -> Self {
        let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard fields.map({ Set($0.keys) }) == Set(["schemaVersion", "hiddenModelIDs", "modelOrder"]) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard value.schemaVersion == 1,
              value.hiddenModelIDs == publicIDs(value.hiddenModelIDs),
              value.modelOrder == publicIDs(value.modelOrder) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    public func ordered(_ models: [CodexModel]) -> [CodexModel] {
        let positions = Dictionary(uniqueKeysWithValues: modelOrder.enumerated().map { ($1, $0) })
        return models.enumerated().sorted {
            let first = positions[$0.element.id] ?? Int.max
            let second = positions[$1.element.id] ?? Int.max
            return first == second ? $0.offset < $1.offset : first < second
        }.map(\.element)
    }

    private static func publicIDs(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter {
            $0.range(of: #"^(gpt|claude|gemini)-[A-Za-z0-9.-]+$"#, options: .regularExpression) != nil
                && seen.insert($0).inserted
        }
    }
}
