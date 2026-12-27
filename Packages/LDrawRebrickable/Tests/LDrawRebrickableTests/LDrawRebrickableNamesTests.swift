//
//  LDrawRebrickableNamesTests.swift
//  LDrawRebrickableTests
//
//  Tests for reading the names of parts and colors, and LEGO's design numbers,
//  from the downloads.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//

import Testing
import Foundation
import LDrawInventory
import LDrawRebrickable

@Suite("Names and design numbers from the downloads")
struct LDrawRebrickableNamesTests {

    private func names() throws -> LDrawCatalogNames {
        try LDrawRebrickableNames.catalogNames(from: RebrickableFixtures.downloads)
    }

    /// A copy of the fixtures with one file's text replaced.
    private func downloads(replacing name: String, with text: String) throws -> LDrawRebrickableDownloads {
        let downloads = LDrawRebrickableDownloads(folderURL: RebrickableFixtures.temporaryFolder())
        for file in LDrawRebrickableNames.fileNames() where file != name {
            try RebrickableFixtures.data(ofDownload: file).write(to: downloads.localURL(forFileNamed: file))
        }
        try RebrickableFixtures.gzipped(Data(text.utf8)).write(to: downloads.localURL(forFileNamed: name))
        return downloads
    }

    @Test("Parts and colors get Rebrickable's names")
    func partAndColorNames() throws {
        let names = try names()
        #expect(names.partName(forPartNumber: "3001") == "Brick 2 x 4")
        #expect(names.partName(forPartNumber: "3003") == "Brick 2 x 2, \"quoted\"")
        #expect(names.partName(forPartNumber: "9999") == nil)
        #expect(names.colorName(forColorID: 4) == "Red")
        #expect(names.colorName(forColorID: 9999) == nil)
    }

    @Test("A part gets the design number of its newest element that has one")
    func designNumbers() throws {
        let names = try LDrawRebrickableNames.catalogNames(from: downloads(replacing: "elements", with: """
            element_id,part_num,color_id,design_id
            300126,3001,0,3001
            6000001,3001,71,54321
            6000002,3001,72,
            4211398,3068bpr0092,71,

            """))
        #expect(names.designNumber(forPartNumber: "3001") == "54321")
        #expect(names.designNumber(forPartNumber: "3068bpr0092") == nil)
    }

    @Test("A color gets the first LEGO name in small letters, the one marked for export first, then the lowest")
    func legoColorNames() throws {
        let names = try LDrawRebrickableNames.catalogNames(from: downloads(replacing: "color_mappings", with: """
            id,ext_system,ext_id,ext_descr,is_export_id,is_import_id
            4,LE,21,"[""BR.RED"", ""Bright red""]",True,True
            4,BL,5,"[""Red""]",True,True
            0,LE,342,"[""Conductive black""]",False,True
            0,LE,26,"[""Black"", ""BLACK""]",True,True
            272,LE,428,"[""Earth Blue V.3.""]",True,True
            272,LE,140,"[""Earth blue""]",True,True
            80,LE,298,"[""C.SILVER, DR. L""]",True,True

            """))
        #expect(names.legoColorName(forColorID: 4) == "Bright Red")
        #expect(names.legoColorName(forColorID: 0) == "Black")
        #expect(names.legoColorName(forColorID: 272) == "Earth Blue")
        #expect(names.legoColorName(forColorID: 80) == nil)
    }

    @Test("A missing file or column is an error")
    func missing() throws {
        let empty = LDrawRebrickableDownloads(folderURL: RebrickableFixtures.temporaryFolder())
        #expect(throws: (any Error).self) { try LDrawRebrickableNames.catalogNames(from: empty) }

        let noDesigns = try downloads(replacing: "elements", with: "element_id,part_num,color_id\n300121,3001,4\n")
        #expect(throws: (any Error).self) { try LDrawRebrickableNames.catalogNames(from: noDesigns) }
    }
}
