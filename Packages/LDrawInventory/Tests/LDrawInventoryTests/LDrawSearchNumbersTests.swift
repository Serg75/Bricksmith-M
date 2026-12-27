//
//  LDrawSearchNumbersTests.swift
//  LDrawInventoryTests
//
//  Tests for the numbers a search finds parts by, and for how the store keeps
//  them.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//

import Testing
import Foundation
import LDrawInventory

@Suite("Numbers to search by")
final class LDrawSearchNumbersTests {

    private let folder: URL

    init() {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LDrawSearchNumbersTests-\(UUID().uuidString)", isDirectory: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func store() -> LDrawInventoryStore {
        LDrawInventoryStore(folderURL: folder)
    }

    private func numbers(stamp: String? = "one") -> LDrawSearchNumbers {
        LDrawSearchNumbers(brickLinkNumbers: ["6141": ["4073", "6141"], "3001": []],
                           designNumbers: ["6141": ["6141", "30057"]], legoColorNumbers: [0: ["26", "342"]],
                           elements: ["614126": "6141 0", "300121": "3001 4"],
                           sharedBrickLinkNumbers: ["6141": ["6141x", "6141"], "970C00": ["970c03", "970c22"]],
                           numbersDecidedByColor: ["970C00"],
                           bricklinkColors: [11: [0], 77: [1103, 148]], stamp: stamp)
    }

    private func check(_ numbers: LDrawSearchNumbers) {
        #expect(numbers.bricklinkNumbers(forPartNumber: "6141") == ["4073", "6141"])
        #expect(numbers.bricklinkNumbers(forPartNumber: "3001") == [])
        #expect(numbers.designNumbers(forPartNumber: "6141") == ["6141", "30057"])
        #expect(numbers.designNumbers(forPartNumber: "9999") == [])
        #expect(numbers.legoColorNumbers(forColorID: 0) == ["26", "342"])
        #expect(numbers.legoColorNumbers(forColorID: 4) == [])
        #expect(numbers.partNumbers(forBrickLinkNumber: "4073") == ["6141"])
        #expect(numbers.partNumbers(forBrickLinkNumber: "6141") == ["6141x", "6141"])
        #expect(numbers.partNumbers(forBrickLinkNumber: "9999") == [])
        #expect(numbers.partNumbers(forBrickLinkNumber: "970c00") == ["970c03", "970c22"])
        #expect(numbers.colorDecidesPart(forBrickLinkNumber: "970c00"))
        #expect(numbers.colorDecidesPart(forBrickLinkNumber: "6141") == false)
        #expect(numbers.colorIDs(forBrickLinkColorID: 11) == [0])
        #expect(numbers.colorIDs(forBrickLinkColorID: 77) == [1103, 148])
        #expect(numbers.colorIDs(forBrickLinkColorID: 5) == [])
        #expect(numbers.elementCount == 2)
        #expect(numbers.stamp == "one")
        var color = -1
        #expect(numbers.partNumber(forElementID: "300121", colorID: &color) == "3001")
        #expect(color == 4)
        #expect(numbers.partNumber(forElementID: "30012", colorID: nil) == nil)
    }

    @Test("Numbers are the same once saved and read back by a new store")
    func roundTrip() throws {
        check(numbers())
        #expect(store().searchNumbers() == nil)
        try store().saveSearchNumbers(numbers())
        check(try #require(store().searchNumbers()))
    }

    @Test("Entries that do not read are skipped, and a file with no elements is none")
    func badEntries() throws {
        let read = try #require(LDrawSearchNumbers(dictionary: [
            "elements": ["1": "3001 4", "2": 7, "3": "nospace"],
            "bricklinkNumbers": ["3001": ["a list"], "3002": "3002"],
        ]))
        #expect(read.partNumber(forElementID: "1", colorID: nil) == "3001")
        #expect(read.partNumber(forElementID: "2", colorID: nil) == nil)
        #expect(read.partNumber(forElementID: "3", colorID: nil) == nil)
        #expect(read.bricklinkNumbers(forPartNumber: "3001") == [])
        #expect(read.bricklinkNumbers(forPartNumber: "3002") == ["3002"])
        #expect(LDrawSearchNumbers(dictionary: ["designNumbers": ["3001": "3001"]]) == nil)
        #expect(LDrawSearchNumbers(dictionary: nil) == nil)
    }

    @Test("Numbers are read in the background, once, and those saved meanwhile are kept") @MainActor
    func load() async throws {
        try store().saveSearchNumbers(numbers(stamp: "old"))

        let first = store()
        await withCheckedContinuation { continuation in
            first.loadSearchNumbers { continuation.resume() }
        }
        try FileManager.default.removeItem(at: folder)
        #expect(first.searchNumbers()?.stamp == "old")

        try store().saveSearchNumbers(numbers(stamp: "old"))
        let second = store()
        await withCheckedContinuation { continuation in
            second.loadSearchNumbers { continuation.resume() }
            try? second.saveSearchNumbers(numbers(stamp: "new"))
        }
        #expect(second.searchNumbers()?.stamp == "new")
    }
}
