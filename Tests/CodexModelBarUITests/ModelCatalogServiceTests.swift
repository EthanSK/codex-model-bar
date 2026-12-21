import Foundation
import XCTest
@testable import CodexModelBar
import CodexModelBarCore

final class ModelCatalogServiceTests: XCTestCase {
    func testOpusReplacementKeepsOldChatsRecognizableAndOnlyShowsTheNewButton() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let profile = try ModelDefaults.read(Data(contentsOf: root.appendingPathComponent("Resources/model-defaults.json")))
        let old = CodexModel(id: "claude-opus-5-5", displayName: "Opus 5.5")
        let observed = CodexModelParsing.parseModelsCache(Data(#"""
        {"models":[
            {"slug":"claude-fable-5-2","display_name":"Fable 5.2"},
            {"slug":"claude-opus-5-5","display_name":"Opus 5.5","visibility":"hide"},
            {"slug":"gpt-6.3-astra","display_name":"GPT-6.3 Astra"},
            {"slug":"claude-opus-5-6","display_name":"Opus 5.6","visibility":"list"}
        ]}
        """#.utf8))
        let all = profile.ordered(ModelCatalogService.merge(saved: [old], observed: observed))
        for hidden in [profile.hiddenModelIDs, []] {
            XCTAssertEqual(all.filter { !$0.hidden && !hidden.contains($0.id) }.map(\.id),
                           ["gpt-6.3-astra", "claude-opus-5-6", "claude-fable-5-2"])
        }
        for minor in [5, 6] {
            XCTAssertEqual(CurrentModelMatcher.selection(forButtonTitle: "Opus 5.\(minor) Extra High", among: all),
                           CurrentSelection(modelID: "claude-opus-5-\(minor)", effort: "xhigh"))
        }
    }

    func testStartupAndRefreshRegroupUnlistedGenerationsAndKeepOlderChatMetadata() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let barCache = directory.appendingPathComponent("bar.json")
        let codexCache = directory.appendingPathComponent("codex.json")
        let old = CodexModel(id: "gpt-6.2-astra", displayName: "GPT-6.2-Astra",
                             supportedEfforts: ["high"], speedTiers: [.ultrafast])
        let profile = ModelDefaults(hiddenModelIDs: [old.id],
                                    modelOrder: ["gpt-6.2-sol", old.id, "claude-opus-5-5", "gemini-4-neon"])
        let service = ModelCatalogService(cacheURL: barCache, codexCacheURL: codexCache, defaults: profile)
        let original = [old, CodexModel(id: "claude-opus-5-5", displayName: "Opus 5.5"),
                        CodexModel(id: "gemini-4-neon", displayName: "Gemini 4 Neon"),
                        CodexModel(id: "gpt-6.3-astra", displayName: "GPT-6.3-Astra")]
        try JSONEncoder().encode(original).write(to: barCache)
        try Data(#"{"models":[{"slug":"gpt-6.3-astra","display_name":"GPT-6.3-Astra"}]}"#.utf8).write(to: codexCache)
        XCTAssertEqual(service.loadCachedModels(), [old, original[3], original[1], original[2]])
        try Data(#"{"models":[{"slug":"gpt-7-sol"},{"slug":"gpt-6.10-astra"}]}"#.utf8).write(to: codexCache)
        let refreshed = expectation(description: "New versions land with their class")
        let expected = ["gpt-7-sol", old.id, "gpt-6.3-astra", "gpt-6.10-astra", "claude-opus-5-5", "gemini-4-neon"]
        service.refresh(codexAppURL: nil) { models in
            XCTAssertEqual(models?.map(\.id), expected)
            XCTAssertEqual(models?.first { $0.id == old.id }, old)
            XCTAssertEqual(CurrentModelMatcher.selection(forButtonTitle: "GPT-6.2 Astra High", among: models ?? []),
                           CurrentSelection(modelID: old.id, effort: "high"))
            refreshed.fulfill()
        }
        wait(for: [refreshed], timeout: 5)
        XCTAssertEqual(try JSONDecoder().decode([CodexModel].self, from: Data(contentsOf: barCache)).map(\.id), expected)
        XCTAssertEqual(service.loadCachedModels().map(\.id), expected)
    }

    func testPartialCacheCannotRemoveGPTButtonsOrComposerRecognitionEvenAfterRestart() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("model-bar-catalog-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let barCache = directory.appendingPathComponent("bar.json")
        let codexCache = directory.appendingPathComponent("codex.json")
        let full = [
            CodexModel(id: "gpt-6-astra", displayName: "GPT-6-Astra", supportedEfforts: ["low", "medium", "high", "xhigh", "max", "ultra"]),
            CodexModel(id: "gpt-6-sol", displayName: "GPT-6-Sol", supportedEfforts: ["low", "medium", "high", "xhigh", "max", "ultra"]),
            CodexModel(id: "claude-opus-5-5", displayName: "Opus 5.5"),
            CodexModel(id: "claude-fable-5-1", displayName: "Fable 5.1"),
        ]
        try JSONEncoder().encode(full).write(to: barCache)
        // Observed production rewrite omitted GPT-6 while the desktop still
        // displayed GPT-6 Sol High. The bar previously collapsed to two buttons.
        try Data("""
            {"models":[
                {"slug":"claude-opus-5-5","display_name":"Opus 5.5","visibility":"list"},
                {"slug":"claude-fable-5-1","display_name":"Fable 5.1","visibility":"list"}
            ]}
            """.utf8).write(to: codexCache)
        let service = ModelCatalogService(cacheURL: barCache, codexCacheURL: codexCache)
        XCTAssertEqual(service.loadCachedModels(), full)
        let refreshed = expectation(description: "Partial snapshot merged")
        service.refresh(codexAppURL: nil) { models in
            XCTAssertEqual(models, full)
            XCTAssertEqual(CurrentModelMatcher.selection(forButtonTitle: "GPT-6 Sol High", among: models ?? []),
                           CurrentSelection(modelID: "gpt-6-sol", effort: "high"))
            refreshed.fulfill()
        }
        wait(for: [refreshed], timeout: 5)
        let restarted = ModelCatalogService(cacheURL: barCache, codexCacheURL: codexCache)
        XCTAssertEqual(restarted.loadCachedModels(), full)
        XCTAssertEqual(try JSONDecoder().decode([CodexModel].self, from: Data(contentsOf: barCache)), full)
    }

    func testRefreshStillAppliesExplicitHidingAndUpdatedReasoningMetadata() {
        let saved = [CodexModel(id: "sol", displayName: "Sol", supportedEfforts: ["low", "high"]),
                     CodexModel(id: "old", displayName: "Old")]
        let observed = [CodexModel(id: "old", displayName: "Old", hidden: true),
                        CodexModel(id: "sol", displayName: "Sol", supportedEfforts: ["low", "high", "max"]),
                        CodexModel(id: "new", displayName: "New")]
        let merged = ModelCatalogService.merge(saved: saved, observed: observed)
        XCTAssertEqual(merged.map(\.id), ["sol", "old", "new"])
        XCTAssertEqual(merged[0].supportedEfforts, ["low", "high", "max"])
        XCTAssertTrue(merged[1].hidden)
    }

    func testCodexCacheReplacesOlderGPTOnlyBarSnapshot() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-bar-catalog-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let barCache = directory.appendingPathComponent("bar.json")
        let codexCache = directory.appendingPathComponent("codex.json")
        try JSONEncoder().encode([
            CodexModel(id: "gpt-6-sol", displayName: "GPT-6-Sol"),
            CodexModel(id: "gpt-5.6-sol", displayName: "GPT-5.6-Sol"),
        ]).write(to: barCache)
        try Data("""
            {"models":[
                {"slug":"gpt-6-sol","display_name":"GPT-6-Sol","visibility":"list"},
                {"slug":"gpt-5.6-sol","display_name":"GPT-5.6-Sol","visibility":"hide"},
                {"slug":"claude-opus-5-5","display_name":"Opus 5.5","visibility":"list"},
                {"slug":"claude-fable-5-1","display_name":"Fable 5.1","visibility":"list"}
            ]}
            """.utf8).write(to: codexCache)

        let service = ModelCatalogService(cacheURL: barCache, codexCacheURL: codexCache)
        XCTAssertEqual(service.loadCachedModels().filter { !$0.hidden }.map(\.id),
                       ["gpt-6-sol", "claude-opus-5-5", "claude-fable-5-1"])

        let refreshed = expectation(description: "Codex cache refresh")
        service.refresh(codexAppURL: nil) { models in
            XCTAssertEqual(models?.filter { !$0.hidden }.map(\.id),
                           ["gpt-6-sol", "claude-opus-5-5", "claude-fable-5-1"])
            refreshed.fulfill()
        }
        wait(for: [refreshed], timeout: 5)
        XCTAssertEqual(try JSONDecoder().decode([CodexModel].self, from: Data(contentsOf: barCache))
            .filter { !$0.hidden }.map(\.id),
            ["gpt-6-sol", "claude-opus-5-5", "claude-fable-5-1"])
    }
}
