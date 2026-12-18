//
//  LDrawRebrickableExportLiveTests.swift
//  LDrawRebrickableTests
//
//  Downloads Rebrickable's real mapping files and measures how many lots of
//  real models get a BrickLink number and color and a LEGO element. Runs only
//  when REBRICKABLE_LIVE_FOLDER names a folder to download into and
//  EXPORT_CHECK_MODELS lists model files, joined by ":". LDRAW_PART_CATALOG
//  may name an "LDraw Parts.plist" for the library's keywords.
//
//      REBRICKABLE_LIVE_FOLDER=/tmp/rb EXPORT_CHECK_MODELS="a.mpd:b.ldr" \
//          swift test --filter LDrawRebrickableExportLiveTests
//
//  Created by Sergey Slobodenyuk on 2026-12-18.
//

import Testing
import Foundation
import LDrawCore
import LDrawInventory
import LDrawRebrickable

private let environment = ProcessInfo.processInfo.environment

@Suite("Live export numbers",
       .enabled(if: environment["REBRICKABLE_LIVE_FOLDER"] != nil && environment["EXPORT_CHECK_MODELS"] != nil))
struct LDrawRebrickableExportLiveTests {

    private let folder = URL(fileURLWithPath: environment["REBRICKABLE_LIVE_FOLDER"] ?? "/nonexistent")

    private func report(_ line: String) {
        print("LIVE: \(line)")
    }

    private func percent(_ part: Int, _ whole: Int) -> String {
        whole == 0 ? "-" : String(format: "%.1f%%", 100 * Double(part) / Double(whole))
    }

    /// Every part number in the part list.
    private func knownParts(_ downloads: LDrawRebrickableDownloads) throws -> Set<String> {
        let reader = try LDrawRebrickableCSVReader(url: downloads.localURL(forFileNamed: "parts"))
        let column = Int(reader.index(ofColumn: "part_num"))
        var known = Set<String>()
        try reader.enumerateRows { fields, _ in
            if column < fields.count { known.insert(fields[column]) }
        }
        return known
    }

    /// Each part and color in the model, its submodels walked through, with
    /// how many there are. The main color takes the color of the line above.
    private func lots(ofModelAt path: String) throws -> [String: [Int: Int]] {
        let text = try String(contentsOfFile: path, encoding: .utf8)
        var files: [String: [[String]]] = [:]
        var order: [String] = []
        var current: String?

        for line in text.components(separatedBy: .newlines) {
            let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
            if tokens.count >= 3, tokens[0] == "0", tokens[1].uppercased() == "FILE" {
                current = tokens[2...].joined(separator: " ").lowercased()
                files[current!] = []
                order.append(current!)
                continue
            }
            if current == nil {
                current = "main"
                files["main"] = []
                order.append("main")
            }
            files[current!]!.append(tokens)
        }

        // A section with geometry of its own, or that says it is a part, is
        // a part carried in the file.
        func isPart(_ name: String) -> Bool {
            let lines = files[name] ?? []
            if lines.prefix(12).contains(where: { $0.count >= 3 && $0[0] == "0"
                && ["!LDRAW_ORG", "LDRAW_ORG"].contains($0[1].uppercased()) && $0[2].lowercased().contains("part") }) {
                return true
            }
            return lines.contains { ["3", "4"].contains($0.first ?? "") }
        }

        var lots: [String: [Int: Int]] = [:]
        func walk(_ name: String, _ color: Int, _ depth: Int) {
            for tokens in files[name] ?? [] where tokens.count >= 15 && tokens[0] == "1" {
                let own = Int(tokens[1]) ?? 16
                let lineColor = (own == 16) ? color : own
                let reference = tokens[14...].joined(separator: " ").lowercased()
                    .replacingOccurrences(of: "\\", with: "/")
                if files[reference] != nil, depth < 30, !isPart(reference) {
                    walk(reference, lineColor, depth + 1)
                } else {
                    let part = LDrawPartIdentity.normalizedPartName(reference) ?? reference
                    lots[part, default: [:]][lineColor, default: 0] += 1
                }
            }
        }
        if let first = order.first { walk(first, 16, 0) }
        return lots
    }

    @Test("Most lots of real models get BrickLink numbers and LEGO elements")
    func coverage() async throws {
        let downloads = LDrawRebrickableDownloads(folderURL: folder)
        let names = LDrawRebrickableDownloads.exportFileNames() + ["parts"]
        let (_, error): ([String], Error?) = await withCheckedContinuation { continuation in
            _ = downloads.updateFiles(named: names, force: false, completionQueue: DispatchQueue(label: "live")) {
                continuation.resume(returning: ($0, $1))
            }
        }
        #expect(error == nil, "\(String(describing: error))")

        let reading = Date()
        let mappings = try LDrawRebrickableMappings(downloads: downloads)
        let numbers = mappings.exportNumbers
        report(String(format: "read in %.1f s: %d parts with a BrickLink number, %d with elements",
                      Date().timeIntervalSince(reading), numbers.bricklinkPartCount, numbers.elementPartCount))

        var records: [[AnyHashable: Any]]?
        if let path = environment["LDRAW_PART_CATALOG"],
           let data = FileManager.default.contents(atPath: path),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let parts = plist[PARTS_LIST_KEY] as? [String: [AnyHashable: Any]] {
            records = Array(parts.values)
        }
        let known = try knownParts(downloads)
        let colorLinks = LDrawRebrickableColors.builtInColorLinks()
        let data = LDrawPartIdentity.rebrickableData(withPartLinks: nil, colorLinks: colorLinks, relations: nil,
                                                     knownPartNumbers: known, rubberPartNumbers: nil)
        let identity = LDrawPartIdentity(catalogRecords: records, rebrickableData: data, overrides: nil)

        for path in environment["EXPORT_CHECK_MODELS"]!.split(separator: ":").map(String.init) {
            let lots = try lots(ofModelAt: path)
            let count = lots.values.reduce(0) { $0 + $1.count }
            report("\((path as NSString).lastPathComponent): \(count) lots")

            var bricklink = 0, elements = 0
            var misses: [String] = []
            for (part, colors) in lots {
                let number = identity.rebrickablePartNumber(forPartName: part)
                let bricklinkPart = number.flatMap { numbers.bricklinkPartNumber(forPartNumber: $0) }
                for color in colors.keys {
                    let colorID = identity.rebrickableColorID(forColorCode: LDrawColorT(rawValue: Int32(color))!)
                    let bricklinkColor = numbers.bricklinkColorID(forColorID: colorID)
                    if bricklinkPart != nil && bricklinkColor != LDrawExportColorNone {
                        bricklink += 1
                    } else {
                        misses.append("\(part)/\(color)")
                    }
                    if let number, numbers.elementID(forPartNumber: number, colorID: colorID) != nil {
                        elements += 1
                    }
                }
            }
            report("  BrickLink part and color \(bricklink) (\(percent(bricklink, count))), "
                   + "LEGO element \(elements) (\(percent(elements, count)))")
            report("  missed: \(misses.sorted().prefix(20).joined(separator: ", "))")
            #expect(Double(bricklink) >= 0.85 * Double(count), "\(path)")
        }
    }
}
