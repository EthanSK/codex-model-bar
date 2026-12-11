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

    /// “Smallest to biggest”, then “oldest to newest”. The release profile owns the
    /// class order, so a new generation needs no code or profile edit. — GPT-6.3 Astra
    public func ordered(_ models: [CodexModel]) -> [CodexModel] {
        var providers = [Substring: Int]()
        var families = [String: Int]()
        for (index, id) in modelOrder.enumerated() {
            let provider = id.prefix { $0 != "-" }
            if providers[provider] == nil { providers[provider] = index }
            let family = Self.family(of: id)
            if families[family] == nil { families[family] = index }
        }
        let ranked = models.map { model in
            (model: model, provider: providers[model.id.prefix { $0 != "-" }] ?? Int.max,
             family: families[Self.family(of: model.id)] ?? Int.max)
        }
        return ranked.sorted {
            if $0.provider != $1.provider { return $0.provider < $1.provider }
            if $0.family != $1.family { return $0.family < $1.family }
            // Stable sort retains discovery order when the profile gives no size ranking.
            guard $0.family != Int.max else { return false }
            return $0.model.id.compare($1.model.id, options: .numeric) == .orderedAscending
        }.map(\.model)
    }

    /// Match version components in gpt-6.3-astra, claude-opus-5-5 and gemini-4-neon
    /// without discarding family or variant names. — GPT-6.3 Astra
    private static func family(of id: String) -> String {
        id.replacingOccurrences(of: #"(?<=-)[0-9]+(?:[.-][0-9]+)*(?=-|$)"#,
                                with: "#", options: .regularExpression)
    }

    private static func publicIDs(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter {
            $0.range(of: #"^(gpt|claude|gemini)-[A-Za-z0-9.-]+$"#, options: .regularExpression) != nil
                && seen.insert($0).inserted
        }
    }
}
