//
//  LDrawPartLimitSessionTests.swift
//  LDrawFeaturesTests
//
//  Tests for the session that holds the editor's parts limit.
//
//  Created by Sergey Slobodenyuk on 2026-10-26.
//

import Testing
import Foundation
import LDrawCore
import LDrawFeatures
import LDrawInventory

@Suite("Parts limit session")
final class LDrawPartLimitSessionTests {

    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("LDrawPartLimitSessionTests-\(UUID().uuidString)", isDirectory: true)

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func set(_ number: String, _ part: String) -> LDrawSetInventory {
        let item = LDrawInventoryItem(rebrickablePartNumber: part, rebrickableColorID: 4, ldrawPartName: nil,
                                      ldrawColorCode: LDrawColorT(rawValue: -1)!, quantity: 2, spareQuantity: 0)
        return LDrawSetInventory(setNumber: number, name: number, year: 2025, themeName: nil, imageURL: nil,
                                 items: [item], fetchDate: nil, source: nil)
    }

    /// Counts the session's notifications while `body` runs.
    private func posts(of session: LDrawPartLimitSession, during body: () throws -> Void) rethrows -> Int {
        var count = 0
        let observer = NotificationCenter.default.addObserver(forName: .LDrawPartLimitDidChange,
                                                              object: session, queue: nil) { _ in count += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        try body()
        return count
    }

    @Test("A session starts with no limit, and a new limit builds a new table and posts once")
    func settingTheLimit() throws {
        let store = LDrawInventoryStore(folderURL: folder)
        try store.saveSetInventory(set("42115-1", "3001"))
        try store.saveRebrickableIdentityData(LDrawPartIdentity.rebrickableData(
            withPartLinks: nil, colorLinks: [4: 4], relations: nil, knownPartNumbers: nil, rubberPartNumbers: nil))
        let session = LDrawPartLimitSession(store: store)

        #expect(session.limit.kind == .none)
        #expect(session.table.limit.isRestricting == false)

        let count = posts(of: session) {
            session.limit = LDrawPartLimit.inventory("42115-1")
            session.limit = LDrawPartLimit.inventory("42115-1")
        }
        #expect(count == 1)
        #expect(session.table.ownedCount(forPartNamed: "3001.dat", colorCode: LDrawColorT(rawValue: 4)!) == 2)
    }

    @Test("A limit on an inventory the store lacks is in force as no limit, until the set is imported")
    func missingInventory() throws {
        let store = LDrawInventoryStore(folderURL: folder)
        let session = LDrawPartLimitSession(store: store)
        session.limit = LDrawPartLimit.inventory("42115-1")

        #expect(session.limit.kind == .inventory)
        #expect(session.table.limit.kind == .none)

        let count = try posts(of: session) { try store.saveSetInventory(set("42115-1", "3001")) }
        #expect(count >= 1)
        #expect(session.table.limit.kind == .inventory)
    }

    @Test("The part library's keywords reach the identity map")
    func catalogRecords() throws {
        let session = LDrawPartLimitSession(store: LDrawInventoryStore(folderURL: folder))
        session.setCatalogRecords([[PART_NUMBER_KEY: "2431px7.dat", PART_KEYWORDS_KEY: ["Rebrickable 2431pr0014"]]],
                                  rubberColorCodes: nil)
        #expect(session.identity.rebrickablePartNumber(forPartName: "2431px7.dat") == "2431pr0014")
    }

    @Test("The identity map built off the main thread is kept, and later callers get it at once")
    @MainActor
    func preparingTheIdentity() async throws {
        let store = LDrawInventoryStore(folderURL: folder)
        try store.saveRebrickableIdentityData(LDrawPartIdentity.rebrickableData(
            withPartLinks: nil, colorLinks: nil, relations: [["M", "12825", "2555"]], knownPartNumbers: nil,
            rubberPartNumbers: nil))
        let session = LDrawPartLimitSession(store: store)

        #expect(session.preparedIdentity == nil)
        await withCheckedContinuation { done in
            session.prepareIdentity { done.resume() }
        }
        let prepared = try #require(session.preparedIdentity)
        #expect(prepared.moldVariants(ofPartNumber: "2555") == ["12825"])
        #expect(session.identity === prepared)

        var calledAtOnce = false
        session.prepareIdentity { calledAtOnce = true }
        #expect(calledAtOnce)
    }

    @Test("A table built off the main thread is kept, and later callers get it at once")
    @MainActor
    func preparingATable() async throws {
        let store = LDrawInventoryStore(folderURL: folder)
        try store.saveSetInventory(set("42115-1", "3001"))
        try store.saveRebrickableIdentityData(LDrawPartIdentity.rebrickableData(
            withPartLinks: nil, colorLinks: [4: 4], relations: nil, knownPartNumbers: nil, rubberPartNumbers: nil))
        let session = LDrawPartLimitSession(store: store)
        let limit = LDrawPartLimit.inventory("42115-1")

        let table = await withCheckedContinuation { done in
            session.prepareTable(for: limit) { done.resume(returning: $0) }
        }
        #expect(table.ownedCount(forPartNamed: "3001.dat", colorCode: LDrawColorT(rawValue: 4)!) == 2)
        #expect(session.table(for: limit) === table)

        var calledAtOnce = false
        session.prepareTable(for: limit) { calledAtOnce = ($0 === table) }
        #expect(calledAtOnce)
    }

    @Test("A table for every year reads the catalog off the main thread, and knows a color never made")
    @MainActor
    func preparingACatalogTable() async throws {
        let store = LDrawInventoryStore(folderURL: folder)
        try store.saveRebrickableIdentityData(LDrawPartIdentity.rebrickableData(
            withPartLinks: nil, colorLinks: [1: 1, 4: 4], relations: nil, knownPartNumbers: nil,
            rubberPartNumbers: nil))
        let builder = LDrawPartAvailabilityBuilder()
        builder.notePartNumber("3001", colorID: 4, year: 1990, inDatabaseSet: false)
        try store.saveAvailability(builder.availability(with: nil))

        // A new store reads the catalog from its file, as after a launch.
        let session = LDrawPartLimitSession(store: LDrawInventoryStore(folderURL: folder))
        let everMade = try #require(LDrawPartLimit.availableNow().mutableCopy() as? LDrawMutablePartLimit)
        everMade.yearsBack = 0

        let table = await withCheckedContinuation { done in
            session.prepareTable(for: everMade) { done.resume(returning: $0) }
        }
        #expect(table.hasData)
        #expect(table.status(forPartNamed: "3001.dat", colorCode: LDrawColorT(rawValue: 4)!) == .allowed)
        #expect(table.status(forPartNamed: "3001.dat", colorCode: LDrawColorT(rawValue: 1)!) == .notInColor)
    }

    @Test("Half of a hinge is allowed once the shortcuts are read, and the next session reads no part files",
          .timeLimit(.minutes(1)))
    @MainActor
    func savedShortcuts() async throws {
        let library = folder.appendingPathComponent("library", isDirectory: true)
        let parts = library.appendingPathComponent("parts", isDirectory: true)
        let data = folder.appendingPathComponent("data", isDirectory: true)
        let white = LDrawColorT(rawValue: 15)!
        let files = [
            "73983.dat": """
                0 Hinge Plate  1 x  4 (Complete)
                0 !LDRAW_ORG Shortcut UPDATE 2004-03
                1 16 0 0 0 1 0 0 0 1 0 0 0 1 2429.dat
                1 16 0 0 0 1 0 0 0 1 0 0 0 1 2430.dat
                """,
            "2429.dat": "0 Hinge Plate  1 x  4 Base\n0 !LDRAW_ORG Part UPDATE 2004-03",
            "2430.dat": "0 Hinge Plate  1 x  4 Top\n0 !LDRAW_ORG Part UPDATE 2004-03",
        ]
        try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
        for (name, text) in files {
            try text.write(to: parts.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let paths = LDrawPaths()
        paths.setPreferredLDrawPath(library.path)
        let catalog = URL(fileURLWithPath: paths.partCatalogPath())
        try Data("catalog".utf8).write(to: catalog)

        // Sets have the whole hinge, and never one half alone.
        let store = LDrawInventoryStore(folderURL: data)
        try store.saveRebrickableIdentityData(LDrawPartIdentity.rebrickableData(
            withPartLinks: nil, colorLinks: [15: 15], relations: nil, knownPartNumbers: nil, rubberPartNumbers: nil))
        let builder = LDrawPartAvailabilityBuilder()
        builder.notePartNumber("73983", colorID: 15, year: 1990, inDatabaseSet: false)
        try store.saveAvailability(builder.availability(with: nil))
        let everMade = try #require(LDrawPartLimit.availableNow().mutableCopy() as? LDrawMutablePartLimit)
        everMade.yearsBack = 0

        func launch() -> LDrawPartLimitSession {
            let session = LDrawPartLimitSession(store: LDrawInventoryStore(folderURL: data), paths: paths)
            #expect(session.awaitsShortcuts == false)
            session.limit = everMade
            session.setCatalogRecords(files.keys.sorted().map { [PART_NUMBER_KEY: $0] }, rubberColorCodes: nil)
            #expect(session.awaitsShortcuts)
            return session
        }
        func shortcuts(of session: LDrawPartLimitSession) async throws -> LDrawShortcutMap {
            while session.awaitsShortcuts {
                try await Task.sleep(for: .milliseconds(5))
            }
            return try #require(session.shortcuts)
        }

        let first = launch()
        #expect(first.table.status(forPartNamed: "2429.dat", colorCode: white) == .notAvailable)
        _ = try await shortcuts(of: first)
        #expect(first.table.status(forPartNamed: "2429.dat", colorCode: white) == .allowed)
        #expect(first.table.status(forPartNamed: "2430.dat", colorCode: white) == .allowed)
        let saved = data.appendingPathComponent("shortcuts.json")
        while FileManager.default.fileExists(atPath: saved.path) == false {
            try await Task.sleep(for: .milliseconds(5))
        }

        // With the files gone, only the saved shortcuts know the pieces.
        try FileManager.default.removeItem(at: parts)
        let second = launch()
        #expect(try await shortcuts(of: second).pieces(ofPartNamed: "73983.dat")?.count == 2)
        #expect(second.table.status(forPartNamed: "2429.dat", colorCode: white) == .allowed)

        // A catalog written again means another library, so its files are read.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)],
                                              ofItemAtPath: catalog.path)
        let third = launch()
        #expect(try await shortcuts(of: third).hasPart(named: "73983.dat") == false)
    }

    @Test("The year Available now counts back from can be set")
    func year() {
        let session = LDrawPartLimitSession(store: LDrawInventoryStore(folderURL: folder))
        let now = Calendar.current.component(.year, from: Date())
        #expect(session.currentYear == now)
        session.currentYear = 2020
        #expect(session.currentYear == 2020)
    }
}
