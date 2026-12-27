//
//  LDrawBrickLinkPartsFileTests.swift
//  LDrawInventoryTests
//
//  Tests for reading loose parts from BrickLink's XML.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//

import Testing
import Foundation
import LDrawCore
import LDrawInventory

@Suite("BrickLink's XML lists")
struct LDrawBrickLinkPartsFileTests {

    /// BrickLink's 3010 is two parts of Rebrickable's, and its color 77 two
    /// colors, of which LDraw has the second. Color 97 is one LDraw lacks.
    private let numbers = LDrawSearchNumbers(
        brickLinkNumbers: ["6141": ["4073"], "3010": ["3010"], "3010a": ["3010"],
                           "13731": ["85970"], "85970": ["85970"]],
        designNumbers: [:], legoColorNumbers: [:], elements: [:],
        sharedBrickLinkNumbers: ["3010": ["3010", "3010a"], "85970": ["13731", "85970"],
                                 "970c00": ["970c02", "970c03", "970c22"]],
        numbersDecidedByColor: ["970c00"],
        bricklinkColors: [11: [0], 5: [4], 77: [1103, 148], 97: [1086], 0: [9999]], stamp: nil)

    private let identity = LDrawPartIdentity(
        catalogRecords: nil,
        rebrickableData: LDrawPartIdentity.rebrickableData(withPartLinks: nil, colorLinks: [0: 0, 4: 4, 148: 148],
                                                          relations: nil, knownPartNumbers: nil,
                                                          rubberPartNumbers: nil),
        overrides: nil)

    /// Black hips came with black legs in most sets, and red ones with red.
    private let availability: LDrawPartAvailability = {
        let builder = LDrawPartAvailabilityBuilder()
        for (part, color, sets) in [("970c02", 0, 1), ("970c03", 0, 3), ("970c22", 0, 2), ("970c22", 4, 2),
                                    ("970c03", 4, 1)] {
            for _ in 0..<sets { builder.notePartNumber(part, colorID: color, year: 2020, inDatabaseSet: false) }
        }
        return builder.availability(with: nil)
    }()

    private let library: Set<String> = ["970c02.dat", "6141.dat", "3010.dat", "3010a.dat", "85970.dat", "3001.dat",
                                        "mine.dat"]

    private func file(_ xml: String) throws -> LDrawBrickLinkPartsFile {
        try LDrawBrickLinkPartsFile(data: Data(xml.utf8))
    }

    private func item(_ number: String, _ color: String = "11", _ rest: String = "<MINQTY>1</MINQTY>") -> String {
        "<ITEM><ITEMTYPE>P</ITEMTYPE><ITEMID>\(number)</ITEMID><COLOR>\(color)</COLOR>\(rest)</ITEM>"
    }

    private func read(_ items: String..., overrides: [String: String]? = nil) throws
        -> (items: [LDrawInventoryItem], unknown: [String]) {
        var unknown: NSArray?
        let read = try file("<INVENTORY>\(items.joined())</INVENTORY>")
            .items(with: identity, searchNumbers: numbers, availability: availability, overrides: overrides,
                   libraryHas: { library.contains($0) }, unknownNumbers: &unknown)
        return (read, unknown as? [String] ?? [])
    }

    @Test("Parts and colors become Rebrickable's, with their counts")
    func wantedList() throws {
        let read = try read(item("4073", "5", "<MINQTY>24</MINQTY>"), item(" 3001\n", "11", "<QTY>1,200</QTY>")).items

        #expect(read.map(\.rebrickablePartNumber) == ["6141", "3001"])
        #expect(read.map(\.rebrickableColorID) == [4, 0])
        #expect(read.map(\.quantity) == [24, 1200])
        #expect(read.map(\.spareQuantity) == [0, 0])
        #expect(read.map(\.ldrawPartName) == [nil, nil])
    }

    @Test("Of several parts or colors with one number, the first LDraw has too is taken")
    func sharedNumbers() throws {
        let read = try read(item("3010", "77"), item("85970", "97")).items

        #expect(read.map(\.rebrickablePartNumber) == ["3010", "85970"])
        #expect(read.map(\.rebrickableColorID) == [148, 1086])
    }

    @Test("Where the color decides the part, it is the usual one in that color, though LDraw has another")
    func partByColor() throws {
        let read = try read(item("970c00", "11"), item("970C00", "5"), item("970c00", "77"))

        #expect(read.items.map(\.rebrickablePartNumber) == ["970c03", "970c22", "970c00"])
        #expect(read.unknown == ["970c00"])
    }

    @Test("A spare counts as one, and other versions of listed parts are skipped")
    func sections() throws {
        let read = try read(item("3001", "11", "<QTY>2</QTY><EXTRA>Y</EXTRA>"),
                            item("3010", "11", "<QTY>2</QTY><EXTRA>N</EXTRA><ALTERNATE>N</ALTERNATE>"),
                            item("4073", "11", "<QTY>2</QTY><ALTERNATE>Y</ALTERNATE><MATCHID>1</MATCHID>"),
                            item("4073", "11", "<QTY>2</QTY><COUNTERPART>Y</COUNTERPART>")).items

        #expect(read.map(\.quantity) == [0, 2])
        #expect(read.map(\.spareQuantity) == [2, 0])
    }

    @Test("An item with no count is one, and one with none left is skipped")
    func counts() throws {
        let read = try read(item("3001", "11", ""), item("3001", "11", "<MINQTY/>"), item("3001", "11", "<QTY>0</QTY>"),
                            item("3001", "11", "<QTY>-3</QTY>"), item("3001", "11", "<QTY>many</QTY>")).items

        #expect(read.map(\.quantity) == [1, 1])
    }

    @Test("An item with no color, or color 0, comes in any color, and one with a new color in an unknown one")
    func noColor() throws {
        let bare = "<ITEM><ITEMTYPE>P</ITEMTYPE><ITEMID>3001</ITEMID></ITEM>"

        #expect(try read(bare, item("3001", "0"), item("3001", "999")).items.map(\.rebrickableColorID)
                == [LDrawRebrickableColorAny, LDrawRebrickableColorAny, LDrawRebrickableColorUnknown])
    }

    @Test("Numbers that match nothing are told, and keep their items")
    func unknownNumbers() throws {
        let read = try read(item("mystery1"), item("4073"), item("mystery1", "5"), item("3001"))

        #expect(read.items.map(\.rebrickablePartNumber) == ["mystery1", "6141", "mystery1", "3001"])
        #expect(read.unknown == ["mystery1"])
    }

    @Test("A number the user typed finds its part, but not in place of one LDraw has")
    func typedNumbers() throws {
        let read = try read(item("X77", "5"), item("3001"),
                            overrides: ["mine": "x77", "gone": "3001", "mine.ldr": "x77"])

        #expect(read.items[0].ldrawPartName == "mine.dat")
        #expect(read.items[0].ldrawColorCode.rawValue == 4)
        #expect(read.items[0].rebrickablePartNumber == nil)
        #expect(read.items[1].rebrickablePartNumber == "3001")
        #expect(read.unknown == [])
    }

    @Test("Sets and other items that are not parts are counted and left out")
    func otherItems() throws {
        let set = "<ITEM><ITEMTYPE>S</ITEMTYPE><ITEMID>10274-1</ITEMID><MINQTY>1</MINQTY></ITEM>"
        let read = try file("<INVENTORY>\(set)\(item("3001"))\(set)</INVENTORY>")

        #expect(read.otherItemCount == 2)
        #expect(throws: (any Error).self) { try file("<INVENTORY>\(set)</INVENTORY>") }
    }

    @Test("Spaces, comments, entities and a first line do not matter, and an order reads too")
    func layouts() throws {
        let order = """
            <?xml version="1.0" encoding="UTF-8"?>
            <ORDERS><ORDER><ORDERID>1</ORDERID>
                <ITEM>
                    <ITEMID>3001</ITEMID> <!-- a brick -->
                    <ITEMTYPE>P</ITEMTYPE><COLOR>11</COLOR><QTY>4</QTY><DESCRIPTION>A &amp; B</DESCRIPTION>
                </ITEM>
            </ORDER></ORDERS>
            """
        let items = try file(order).items(with: identity, searchNumbers: numbers, availability: nil, overrides: nil,
                                          libraryHas: { library.contains($0) }, unknownNumbers: nil)

        #expect(items.map(\.quantity) == [4])
    }

    @Test("Other XML, broken XML and an empty list are errors")
    func errors() {
        for text in ["<html><body>Hello</body></html>", "<INVENTORY></INVENTORY>", "<INVENTORY>\(item("3001"))",
                     "hello", ""] {
            #expect(throws: (any Error).self) { try file(text) }
        }
    }

    @Test("XML is told from other lists by its start")
    func startsAsXML() throws {
        #expect(LDrawBrickLinkPartsFile.isXMLData(Data("\u{FEFF}\n <INVENTORY>".utf8)))
        #expect(LDrawBrickLinkPartsFile.isXMLData(try #require("<INVENTORY>".data(using: .utf16))))
        #expect(LDrawBrickLinkPartsFile.isXMLData(Data("Part,Color,Quantity\n<,1,1".utf8)) == false)
        #expect(LDrawBrickLinkPartsFile.isXMLData(Data()) == false)
    }
}
