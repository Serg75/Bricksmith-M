//
//  LDrawCatalogNamesTests.swift
//  LDrawInventoryTests
//
//  Tests for the names of parts and colors in other catalogs, and for how the
//  store keeps them.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//

import Testing
import Foundation
import LDrawInventory

@Suite("Names of other catalogs")
final class LDrawCatalogNamesTests {

    private let folder: URL

    init() {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LDrawCatalogNamesTests-\(UUID().uuidString)", isDirectory: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func store() -> LDrawInventoryStore {
        LDrawInventoryStore(folderURL: folder)
    }

    private func names(stamp: String? = "one") -> LDrawCatalogNames {
        LDrawCatalogNames(partNames: ["3001": "Brick 2 x 4"], designNumbers: ["3001": "3001"],
                          colorNames: [71: "Light Bluish Gray"], legoColorNames: [71: "Bright red"],
                          stamp: stamp)
    }

    private func numbers() -> LDrawExportNumbers {
        LDrawExportNumbers(bricklinkParts: ["3001": "3001"], bricklinkColors: [71: 86], bricklinkColorNames: [:],
                           elements: [:], date: nil)
    }

    @Test("Names are saved and read back by a new store")
    func roundTrip() throws {
        #expect(store().hasCatalogNames() == false)
        #expect(store().catalogNames() == nil)
        try store().saveCatalogNames(names())

        let store = store()
        #expect(store.hasCatalogNames())
        let read = try #require(store.catalogNames())
        #expect(read.partName(forPartNumber: "3001") == "Brick 2 x 4")
        #expect(read.partName(forPartNumber: "3002") == nil)
        #expect(read.designNumber(forPartNumber: "3001") == "3001")
        #expect(read.colorName(forColorID: 71) == "Light Bluish Gray")
        #expect(read.legoColorName(forColorID: 71) == "Bright red")
        #expect(read.legoColorName(forColorID: 4) == nil)
        #expect(read.partCount == 1)
        #expect(read.stamp == "one")
    }

    @Test("Entries that do not read are skipped, and a file with no part names is none")
    func badEntries() throws {
        let read = try #require(LDrawCatalogNames(dictionary: [
            "partNames": ["3001": "Brick 2 x 4", "3002": 7], "colorNames": ["x": "No id", "4": "Red"],
        ]))
        #expect(read.partCount == 1)
        #expect(read.colorName(forColorID: 4) == "Red")
        #expect(read.stamp == nil)
        #expect(LDrawCatalogNames(dictionary: ["colorNames": ["4": "Red"]]) == nil)
        #expect(LDrawCatalogNames(dictionary: nil) == nil)
    }

    @Test("Names and numbers are read in the background, once") @MainActor
    func load() async throws {
        try store().saveCatalogNames(names())
        try store().saveExportNumbers(numbers())

        let store = store()
        await withCheckedContinuation { continuation in
            store.loadNames { continuation.resume() }
        }
        // Read already, so losing the files changes nothing.
        try FileManager.default.removeItem(at: folder)
        #expect(store.catalogNames()?.partName(forPartNumber: "3001") == "Brick 2 x 4")
        #expect(store.exportNumbers()?.bricklinkColorID(forColorID: 71) == 86)

        var ran = false
        store.loadNames { ran = true }
        #expect(ran)
    }

    @Test("Names saved while the old ones are read are kept") @MainActor
    func savedDuringLoad() async throws {
        try store().saveCatalogNames(names(stamp: "old"))

        let store = store()
        await withCheckedContinuation { continuation in
            store.loadNames { continuation.resume() }
            try? store.saveCatalogNames(names(stamp: "new"))
        }
        #expect(store.catalogNames()?.stamp == "new")
    }
}
