//
//  LDrawPartLibraryAddPartsTests.swift
//  LDrawCoreTests
//
//  Tests for adding a few part files to the catalog without a scan.
//

import Testing
import Foundation
import LDrawCore

@Suite("Adding part files to the catalog")
struct LDrawPartLibraryAddPartsTests {

    private func library() -> LDrawPartLibrary {
        let catalog: [String: Any] = [
            PARTS_CATALOG_KEY: ["Brick": [[PART_NUMBER_KEY: "3001.dat"]]],
            PARTS_LIST_KEY: ["3001.dat": [PART_NUMBER_KEY: "3001.dat", PART_NAME_KEY: "Brick  2 x  4",
                                          PART_CATEGORY_KEY: "Brick"]],
            VERSION_KEY: "1",
        ]
        let library = LDrawPartLibrary()
        library.setPartCatalog(catalog)
        return library
    }

    private func write(_ text: String, named name: String, in folder: URL) throws -> String {
        let url = folder.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url.path
    }

    @Test("New parts are listed in their category; a known part and a bad file are left out")
    func addsParts() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LDrawPartLibraryAddPartsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let library = library()
        let paths = [
            try write("0 Vehicle Mudguard 4 x 8 x 0.667\n0 Name: 3166.dat\n", named: "3166.dat", in: folder),
            try write("0 Brick  2 x  4 changed\n", named: "3001.dat", in: folder),
            try write("not an LDraw file\n", named: "junk.dat", in: folder),
        ]

        #expect(library.addPartsFromFiles(atPaths: paths) == ["3166.dat"])
        #expect(library.partCatalogRecord(forPartName: "3166.dat")?[PART_NAME_KEY] as? String
                == "Vehicle Mudguard 4 x 8 x 0.667")
        #expect(library.partCatalogRecord(forPartName: "3001.dat")?[PART_NAME_KEY] as? String == "Brick  2 x  4")

        let vehicles = library.partCatalogRecords(inCategory: "Vehicle") as? [[String: Any]]
        #expect(vehicles?.compactMap { $0[PART_NUMBER_KEY] as? String } == ["3166.dat"])
        #expect(library.partCatalogRecords(inCategory: "Brick").count == 1)
    }
}
