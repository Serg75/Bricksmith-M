//
//  LDrawRebrickableMappingsTests.swift
//  LDrawRebrickableTests
//
//  Tests for reading BrickLink's numbers and LEGO's elements from the
//  mapping downloads.
//
//  Created by Sergey Slobodenyuk on 2026-12-18.
//

import Testing
import Foundation
import LDrawInventory
import LDrawRebrickable

@Suite("BrickLink numbers and LEGO elements from the downloads")
struct LDrawRebrickableMappingsTests {

    private func numbers() throws -> LDrawExportNumbers {
        try LDrawRebrickableMappings(downloads: RebrickableFixtures.downloads).exportNumbers
    }

    @Test("A part gets BrickLink's number, the one marked for export first, then the lowest")
    func partNumbers() throws {
        let numbers = try numbers()
        #expect(numbers.bricklinkPartNumber(forPartNumber: "3001") == "3001")
        #expect(numbers.bricklinkPartNumber(forPartNumber: "3068bpr0092") == "3068px92")
        #expect(numbers.bricklinkPartNumber(forPartNumber: "4585st") == "709stk02")
        #expect(numbers.bricklinkPartNumber(forPartNumber: "801") == "801bpb02")
        #expect(numbers.bricklinkPartNumber(forPartNumber: "32006") == nil)
        #expect(numbers.bricklinkPartCount == 4)
    }

    @Test("A color gets BrickLink's id and its first name; a row with no number is skipped")
    func colors() throws {
        let numbers = try numbers()
        #expect(numbers.bricklinkColorID(forColorID: 0) == 11)
        #expect(numbers.bricklinkColorID(forColorID: 71) == 86)
        #expect(numbers.bricklinkColorID(forColorID: 72) == 85)
        #expect(numbers.bricklinkColorID(forColorID: 1050) == LDrawExportColorNone)
        #expect(numbers.bricklinkColorID(forColorID: 9999) == LDrawExportColorNone)
        #expect(numbers.bricklinkColorName(forColorID: 71) == "Light Bluish Gray")
        #expect(numbers.bricklinkColorName(forColorID: 72) == "Dark Bluish Gray")
    }

    @Test("A part in a color gets its highest element, as newer elements are higher")
    func elements() throws {
        let numbers = try numbers()
        #expect(numbers.elementID(forPartNumber: "3001", colorID: 4) == "4161734")
        #expect(numbers.elementID(forPartNumber: "3001", colorID: 0) == "300126")
        #expect(numbers.elementID(forPartNumber: "6541", colorID: 71) == "4542190")
        #expect(numbers.elementID(forPartNumber: "3001", colorID: 71) == nil)
        #expect(numbers.elementPartCount == 3)
    }

    @Test("The numbers read back the same from what the store writes")
    func roundTrip() throws {
        let numbers = try numbers()
        let data = try JSONSerialization.data(withJSONObject: numbers.dictionaryRepresentation())
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let read = try #require(LDrawExportNumbers(dictionary: object))

        #expect(read.bricklinkPartNumber(forPartNumber: "3068bpr0092") == "3068px92")
        #expect(read.bricklinkColorID(forColorID: 71) == 86)
        #expect(read.bricklinkColorName(forColorID: 71) == "Light Bluish Gray")
        #expect(read.elementID(forPartNumber: "3001", colorID: 4) == "4161734")
        #expect(read.bricklinkPartCount == numbers.bricklinkPartCount)
        #expect(read.elementPartCount == numbers.elementPartCount)
    }

    @Test("A missing file or column is an error")
    func missing() throws {
        let folder = RebrickableFixtures.temporaryFolder()
        let downloads = LDrawRebrickableDownloads(folderURL: folder)
        #expect(throws: (any Error).self) { try LDrawRebrickableMappings(downloads: downloads) }

        for name in LDrawRebrickableDownloads.exportFileNames() {
            try RebrickableFixtures.data(ofDownload: name).write(to: downloads.localURL(forFileNamed: name))
        }
        let text = Data("element_id,part_num\n300121,3001\n".utf8)
        try RebrickableFixtures.gzipped(text).write(to: downloads.localURL(forFileNamed: "elements"))
        #expect(throws: (any Error).self) { try LDrawRebrickableMappings(downloads: downloads) }
    }
}
