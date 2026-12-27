//
//  LDrawRebrickableSearchNumbersTests.swift
//  LDrawRebrickableTests
//
//  Tests for reading every BrickLink and LEGO number from the downloads.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//

import Testing
import Foundation
import LDrawInventory
import LDrawRebrickable

@Suite("Numbers to search by from the downloads")
struct LDrawRebrickableSearchNumbersTests {

    /// A folder with these files as downloads.
    private func downloads(_ files: [String: String]) throws -> LDrawRebrickableDownloads {
        let downloads = LDrawRebrickableDownloads(folderURL: RebrickableFixtures.temporaryFolder())
        for (name, text) in files {
            try RebrickableFixtures.gzipped(Data(text.utf8)).write(to: downloads.localURL(forFileNamed: name))
        }
        return downloads
    }

    private func read(_ files: [String: String]) throws -> LDrawSearchNumbers {
        try LDrawRebrickableSearchNumbers.searchNumbers(from: downloads(files))
    }

    private let files = [
        "part_mappings": """
            part_num,ext_system,ext_id,is_export_id,is_import_id
            6141,BL,6141,False,True
            6141,BL,4073,True,True
            6141,BO,771344,True,True
            6141b,BL,4073,True,False
            61332,BL,2780,True,False
            2780,BL,2780,True,True
            970c22,BL,970c00,True,False
            970c03,BL,970c00,True,False
            6141,LE,30057,False,True
            4585st,BL,709stk02,True,False
            4585st,BL,,True,False

            """,
        "color_mappings": """
            id,ext_system,ext_id,ext_descr,is_export_id,is_import_id
            0,LE,342,"[""CONDUCT. BLACK""]",False,True
            0,LE,26,"[""Black""]",True,True
            0,BL,11,"[""Black""]",True,True
            148,BL,77,"[""Pearl Dark Gray""]",True,False
            1103,BL,77,"[""Pearl Dark Gray""]",True,True

            """,
        "elements": """
            element_id,part_num,color_id,design_id
            614126,6141,0,6141
            4542190,6141,0,30057
            6000001,3001,4,
            6000002,3001,x,3001

            """,
    ]

    @Test("Every number is kept, the one marked for export first")
    func everyNumber() throws {
        let numbers = try read(files)
        #expect(numbers.bricklinkNumbers(forPartNumber: "6141") == ["4073", "6141"])
        #expect(numbers.bricklinkNumbers(forPartNumber: "4585st") == ["709stk02"])
        #expect(numbers.designNumbers(forPartNumber: "6141") == ["30057", "6141"])
        #expect(numbers.designNumbers(forPartNumber: "3001") == ["3001"])
        #expect(numbers.legoColorNumbers(forColorID: 0) == ["26", "342"])
    }

    @Test("A BrickLink number leads to its parts and colors, the one Rebrickable reads it as first")
    func fromBrickLink() throws {
        let numbers = try read(files)
        #expect(numbers.partNumbers(forBrickLinkNumber: "4073") == ["6141", "6141b"])
        #expect(numbers.partNumbers(forBrickLinkNumber: "2780") == ["2780", "61332"])
        #expect(numbers.partNumbers(forBrickLinkNumber: "709STK02") == ["4585st"])
        #expect(numbers.partNumbers(forBrickLinkNumber: "771344") == [])
        #expect(numbers.colorDecidesPart(forBrickLinkNumber: "970c00"))
        #expect(["2780", "4073", "709stk02"].allSatisfy { !numbers.colorDecidesPart(forBrickLinkNumber: $0) })
        #expect(numbers.colorIDs(forBrickLinkColorID: 11) == [0])
        #expect(numbers.colorIDs(forBrickLinkColorID: 77) == [1103, 148])
    }

    @Test("Older elements of a part and color are kept too, and one with no color is left out")
    func everyElement() throws {
        let numbers = try read(files)
        #expect(numbers.elementCount == 3)
        for element in ["614126", "4542190"] {
            var color = -1
            #expect(numbers.partNumber(forElementID: element, colorID: &color) == "6141")
            #expect(color == 0)
        }
        #expect(numbers.partNumber(forElementID: "6000002", colorID: nil) == nil)
    }

    @Test("A missing file or column is an error")
    func missing() throws {
        for name in LDrawRebrickableSearchNumbers.fileNames() {
            var fewer = files
            fewer[name] = nil
            #expect(throws: (any Error).self) { try read(fewer) }
            fewer[name] = "element_id,part_num\n1,2\n"
            #expect(throws: (any Error).self) { try read(fewer) }
        }
    }
}
