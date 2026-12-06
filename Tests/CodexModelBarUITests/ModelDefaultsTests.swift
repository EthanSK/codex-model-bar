import XCTest
import CodexModelBarCore
@testable import CodexModelBar

final class ModelDefaultsTests: XCTestCase {
    private func preferences() -> UserDefaults {
        let name = "model-defaults-test-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testNewPreferencesUseFactoryButAnExplicitEmptyChoiceWins() {
        let defaults = preferences()
        let factory = ModelDefaults(hiddenModelIDs: ["gpt-old"])
        XCTAssertEqual(Preferences.hiddenModelIDs(in: defaults, factory: factory), ["gpt-old"])
        defaults.set([String](), forKey: "hiddenModelIDs")
        XCTAssertEqual(Preferences.hiddenModelIDs(in: defaults, factory: factory), [])
        defaults.set(["gemini-4-neon"], forKey: "hiddenModelIDs")
        XCTAssertEqual(Preferences.hiddenModelIDs(in: defaults, factory: factory), ["gemini-4-neon"])
    }

    func testMaintainerSnapshotExportsOnlyModelIDsAndKeepsHiddenRoutes() throws {
        let defaults = preferences()
        defaults.set(["gpt-old"], forKey: "hiddenModelIDs")
        defaults.set("private@example.test", forKey: "account")
        let models = [CodexModel(id: "gpt-new", displayName: "New"),
                      CodexModel(id: "claude-old", displayName: "Old", hidden: true),
                      CodexModel(id: "private-account-name", displayName: "Private")]
        let snapshot = Preferences.snapshotModelDefaults(models: models, defaults: defaults)
        XCTAssertEqual(snapshot.hiddenModelIDs, ["claude-old", "gpt-old"])
        XCTAssertEqual(snapshot.modelOrder, ["gpt-new", "claude-old"])
        let encoded = try JSONEncoder().encode(snapshot)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("private"))
        XCTAssertEqual(try ModelDefaults.read(encoded), snapshot)
    }

    func testMaintainerExportIsOptInAndRefusesForeignSchemas() throws {
        let defaults = preferences()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("model-defaults.json")
        let original = try JSONEncoder().encode(ModelDefaults())
        try original.write(to: target)
        let models = [CodexModel(id: "gemini-4-neon", displayName: "Gemini")]
        Preferences.publishModelDefaults(models: models, defaults: defaults)
        XCTAssertEqual(try Data(contentsOf: target), original)
        defaults.set(target.path, forKey: "maintainerModelDefaultsPath")
        Preferences.publishModelDefaults(models: models, defaults: defaults)
        XCTAssertEqual(try ModelDefaults.read(Data(contentsOf: target)).modelOrder, ["gemini-4-neon"])
        let foreign = Data(#"{"schemaVersion":2,"secret":"leave me alone"}"#.utf8)
        try foreign.write(to: target)
        Preferences.publishModelDefaults(models: models, defaults: defaults)
        XCTAssertEqual(try Data(contentsOf: target), foreign)
    }

    func testNewCatalogueOrderingKeepsUnknownModelsStable() {
        let profile = ModelDefaults(modelOrder: ["gpt-a", "claude-b", "gemini-c"])
        let models = ["unknown-a", "gemini-c", "claude-b", "gpt-a", "unknown-b"].map { CodexModel(id: $0, displayName: $0) }
        XCTAssertEqual(profile.ordered(models).map(\.id), ["gpt-a", "claude-b", "gemini-c", "unknown-a", "unknown-b"])
    }
}
