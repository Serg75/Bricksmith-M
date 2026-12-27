//
//  LDrawLSynthPartsTests.swift
//  UnitTests
//
//  A hose or band keeps its synthesized parts when nothing can make new ones,
//  and takes them along when it is copied, archived or written.
//

import Testing
import Foundation
import LDrawCore

/// Hands out the parts it was given, or none.
private final class FixedBender: NSObject, LDrawLSynthBender {

    var parts: [LDrawPart]?
    var asked = 0

    func parts(for lsynth: LDrawLSynth) -> [LDrawPart]? {
        asked += 1
        return parts
    }
}

// Serialized because the bender is process-wide.
@Suite("LSynth synthesized parts", .serialized)
final class LDrawLSynthPartsTests {

    /// The flag that asks a hose for new parts.
    private static let containerInvalid = CacheFlagsT(rawValue: 4)

    deinit {
        LDrawLSynth.setBender(nil)
    }

    // MARK: - Fixtures

    private func part(_ name: String, x: Double) -> LDrawPart {
        let part = LDrawPart()
        part.setDisplayName(name, parse: false, in: nil)

        var transform = IdentityMatrix4
        transform.element.3.0 = x
        part.setTransformationMatrix(&transform)
        return part
    }

    /// A hose with three constraints and two synthesized parts.
    private func hose() -> LDrawLSynth {
        let hose = LDrawLSynth()
        hose.setLsynthType("FLEX_SYSTEM_HOSE")
        hose.setLsynthClass(.hose)
        hose.group = "hoses"
        for (index, x) in [0.0, 50.0, 100.0].enumerated() {
            hose.insert(part("LS01.dat", x: x), at: index)
        }

        let bender = FixedBender()
        bender.parts = [part("LS50.dat", x: 0), part("LS51.dat", x: 25)]
        LDrawLSynth.setBender(bender)
        hose.synthesize()
        LDrawLSynth.setBender(nil)
        return hose
    }

    private func xOfConstraints(_ hose: LDrawLSynth) -> [Double] {
        hose.subdirectives().compactMap { ($0 as? LDrawPart)?.position().x }
    }

    private func namesOfParts(_ hose: LDrawLSynth) -> [String] {
        hose.synthesizedParts().compactMap { ($0 as? LDrawPart)?.displayName() }
    }

    // MARK: - Making parts

    @Test("A bender's parts become the hose's parts")
    func benderMakesTheParts() {
        #expect(namesOfParts(hose()) == ["LS50.dat", "LS51.dat"])
    }

    @Test("The parts stay when nothing can make new ones")
    func partsStayWithoutAMaker() {
        let hose = hose()

        hose.synthesize()

        #expect(namesOfParts(hose) == ["LS50.dat", "LS51.dat"])
    }

    @Test("The parts stay when the bender does not make this hose")
    func partsStayWhenTheBenderDeclines() {
        let hose = hose()
        let bender = FixedBender()

        LDrawLSynth.setBender(bender)
        hose.synthesize()

        #expect(bender.asked == 1)
        #expect(namesOfParts(hose) == ["LS50.dat", "LS51.dat"])
    }

    // MARK: - A model of the parts

    private func color(_ code: LDrawColorT) -> LDrawColor {
        let color = LDrawColor()
        color.setColorCode(code)
        return color
    }

    private func partsOfModel(_ hose: LDrawLSynth) -> [LDrawPart] {
        (hose.modelOfSynthesizedParts()?.steps() ?? []).compactMap { $0 as? LDrawStep }
            .flatMap { $0.subdirectives() }
            .compactMap { $0 as? LDrawPart }
    }

    @Test("The model has a copy of each synthesized part, where the hose has it")
    func modelHasTheParts() {
        let hose = hose()
        let parts = partsOfModel(hose)

        #expect(parts.map { $0.displayName() } == ["LS50.dat", "LS51.dat"])
        #expect(parts.map { $0.position().x } == [0, 25])
        #expect(parts.allSatisfy { copy in hose.synthesizedParts().contains { $0 === copy } == false })
        #expect(namesOfParts(hose) == ["LS50.dat", "LS51.dat"])
    }

    @Test("A hose with no parts yet makes them for the model")
    func modelMakesTheParts() {
        let hose = LDrawLSynth()
        hose.setLsynthType("FLEX_SYSTEM_HOSE")
        hose.insert(part("LS01.dat", x: 0), at: 0)

        let bender = FixedBender()
        bender.parts = [part("LS50.dat", x: 0)]
        LDrawLSynth.setBender(bender)

        #expect(partsOfModel(hose).map { $0.displayName() } == ["LS50.dat"])
        // Made once, and not again while the hose stays as it is.
        #expect(partsOfModel(hose).count == 1)
        #expect(bender.asked == 1)
    }

    @Test("A hose nothing can make parts for has no model")
    func noPartsNoModel() {
        let hose = LDrawLSynth()

        hose.insert(part("LS01.dat", x: 0), at: 0)
        #expect(hose.modelOfSynthesizedParts() == nil)
    }

    // MARK: - Copies

    @Test("A copy has the type, the group, the constraints in order and the parts")
    func copyKeepsEverything() throws {
        let hose = hose()
        let copy = try #require(hose.copy() as? LDrawLSynth)

        #expect(copy.lsynthType() == "FLEX_SYSTEM_HOSE")
        #expect(copy.lsynthClass() == .hose)
        #expect(copy.group == "hoses")
        #expect(xOfConstraints(copy) == [0, 50, 100])
        #expect(namesOfParts(copy) == ["LS50.dat", "LS51.dat"])
        #expect(copy.write() == hose.write())
    }

    @Test("A copy's parts are its own")
    func copyHasItsOwnParts() throws {
        let hose = hose()
        let copy = try #require(hose.copy() as? LDrawLSynth)
        let first = try #require(copy.synthesizedParts().first as? LDrawPart)

        #expect(hose.synthesizedParts().contains { $0 === first } == false)
    }

    @Test("A copy is not asked to make its parts again")
    func copyIsNotSynthesizedAgain() throws {
        let copy = try #require(hose().copy() as? LDrawLSynth)

        #expect(copy.revalCache(Self.containerInvalid).rawValue == 0)
    }

    @Test("An archived hose comes back with its parts")
    func archiveKeepsTheParts() throws {
        let hose = hose()
        // A group is not archived, for a part either.
        hose.group = nil

        let data = try NSKeyedArchiver.archivedData(withRootObject: hose, requiringSecureCoding: false)
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
        unarchiver.requiresSecureCoding = false
        let decoded = try #require(unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? LDrawLSynth)

        #expect(namesOfParts(decoded) == ["LS50.dat", "LS51.dat"])
        #expect(decoded.revalCache(Self.containerInvalid).rawValue == 0)
        #expect(decoded.write() == hose.write())
    }

    // MARK: - Writing

    @Test("A block that hides its constraints is written back that way")
    func hideIsKept() throws {
        let lines = ["0 SYNTH BEGIN RUBBER_BAND 0", "0 SYNTH HIDE", "0 SYNTH END"]
        let band = try #require(LDrawLSynth(lines: lines,
                                            in: NSRange(location: 0, length: lines.count),
                                            parentGroup: nil))

        #expect(band.write().contains("0 SYNTH HIDE"))
        #expect(try #require(band.copy() as? LDrawLSynth).write().contains("0 SYNTH HIDE"))
    }

    @Test("A block that shows its constraints is written back that way")
    func showIsKept() throws {
        let lines = ["0 SYNTH BEGIN RUBBER_BAND 0", "0 SYNTH SHOW", "0 SYNTH END"]
        let band = try #require(LDrawLSynth(lines: lines,
                                            in: NSRange(location: 0, length: lines.count),
                                            parentGroup: nil))

        #expect(band.write().contains("0 SYNTH SHOW"))
    }
}
