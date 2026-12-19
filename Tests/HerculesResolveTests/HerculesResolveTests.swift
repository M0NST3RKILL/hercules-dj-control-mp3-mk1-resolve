import Foundation
import HerculesResolveCore
import XCTest

final class HerculesResolveTests: XCTestCase {
    private var shippedDefaultsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/HerculesResolve/Resources/profiles.default.json")
    }

    func testHexAndWrapDelta() {
        XCTAssertEqual(parseHexOrInt("0x10"), 16)
        XCTAssertEqual(parseHexOrInt("42"), 42)
        XCTAssertEqual(parseHexOrInt("bad", default: 7), 7)
        XCTAssertEqual(hexString(0x0F), "0x0F")
        XCTAssertEqual(wrapDelta(current: 1, previous: 255), 2)
        XCTAssertEqual(wrapDelta(current: 255, previous: 1), -2)
        XCTAssertEqual(wrapDelta(current: 10, previous: 5), 5)
    }

    func testLayerChainAndCycles() {
        let prof = ProfileConfig(layers: [
            "base": LayerConfig(),
            "child": LayerConfig(inherits: "base"),
            "loopA": LayerConfig(inherits: "loopB"),
            "loopB": LayerConfig(inherits: "loopA"),
        ])
        XCTAssertEqual(layerChain(profile: prof, layer: "child"), ["child", "base"])
        XCTAssertEqual(layerChain(profile: prof, layer: "loopA"), ["loopA", "loopB"])
    }

    func testResolveBindingPrecedence() {
        var prof = ProfileConfig(
            global: ["btn": ActionConfig(["type": .string("key"), "key": .string("g")])],
            layers: [
                "base": LayerConfig(
                    bindings: ["btn": ActionConfig(["type": .string("key"), "key": .string("b")])],
                    modifiers: ["M1": ["btn": ActionConfig(["type": .string("key"), "key": .string("m1")])]]
                ),
                "child": LayerConfig(
                    inherits: "base",
                    bindings: ["btn": ActionConfig(["type": .string("key"), "key": .string("c")])],
                    modifiers: ["M2": ["btn": ActionConfig(["type": .string("key"), "key": .string("m2")])]]
                ),
            ]
        )

        XCTAssertEqual(resolveBinding(profile: prof, layer: "child", mods: [], controlId: "btn").action?.string("key"), "c")
        XCTAssertEqual(resolveBinding(profile: prof, layer: "child", mods: ["M1"], controlId: "btn").action?.string("key"), "m1")
        XCTAssertEqual(resolveBinding(profile: prof, layer: "child", mods: ["M1", "M2"], controlId: "btn").action?.string("key"), "m2")
        XCTAssertEqual(resolveBinding(profile: prof, layer: "child", mods: ["M2", "M1"], controlId: "btn").action?.string("key"), "m1")

        prof.layers["base"]?.bindings.removeAll()
        prof.layers["child"]?.bindings.removeAll()
        XCTAssertEqual(resolveBinding(profile: prof, layer: "child", mods: [], controlId: "btn").source, "Global")
    }

    func testLedConditionEvaluation() {
        let ctx = LedEvalContext(
            buttonState: ["cue_a": true],
            isPlaying: false,
            layer: "Edit",
            heldModifiers: ["TRIM"],
            soloState: [2: true],
            bankOffset: 2
        )
        XCTAssertTrue(evaluateCondition(["control": .string("cue_a")], ctx: ctx))
        XCTAssertTrue(evaluateCondition(["not": .object(["state": .string("is_playing")])], ctx: ctx))
        XCTAssertTrue(evaluateCondition(["all": .array([
            .object(["layer": .string("Edit")]),
            .object(["modifier": .string("TRIM")]),
        ])], ctx: ctx))
        XCTAssertTrue(evaluateCondition(["solo": .int(0)], ctx: ctx))
    }

    func testPresetsAreValid() {
        XCTAssertFalse(PresetLibrary.all.isEmpty)
        for p in PresetLibrary.all {
            XCTAssertTrue(p.controlType.allowedActionTypes.contains(p.action.type), "Invalid preset \(p.title)")
            XCTAssertFalse(shortLabel(p.action).isEmpty)
        }
    }

    func testProfileStoreSeedRecoveryMergeAndImportExport() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let cfgURL = tmp.appendingPathComponent("profiles.json")
        let store = try ProfileStore(fileURL: cfgURL, defaultsURL: shippedDefaultsURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: cfgURL.path))
        XCTAssertNil(store.recoveredFrom)
        XCTAssertEqual(validateConfig(store.config), [])

        // Save creates backup
        try store.save()
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("profiles.backup.json").path))

        // Export + Import
        let expURL = tmp.appendingPathComponent("exported.json")
        try store.exportTo(expURL)
        try store.importFrom(expURL)
        XCTAssertEqual(validateConfig(store.config), [])

        // Corrupt recovery
        try "{corrupt".write(to: cfgURL, atomically: true, encoding: .utf8)
        let recovered = try ProfileStore(fileURL: cfgURL, defaultsURL: shippedDefaultsURL)
        XCTAssertNotNil(recovered.recoveredFrom)
        XCTAssertEqual(validateConfig(recovered.config), [])
    }
}
