//
//  LPubStepGroupTests.swift
//  LDrawCoreTests
//
//  Grammar tests for the LPub MULTI_STEP metas: the lines that mark out the
//  steps printed on one page, and the margins and separator of such a group.
//
//  A line we do not understand stays a generic LPubCommand. Every line is
//  written back as it was typed.
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//

import Testing
import Foundation
import LDrawCore

@Suite("LPub MULTI_STEP metas")
struct LPubStepGroupTests {

    // MARK: - Helpers

    /// Parses one line the way opening a document does and returns the
    /// directive it made.
    private func parse(_ line: String) throws -> LDrawDirective {
        let lines = [line, "0 STEP"]
        let step = try #require(LDrawStep(lines: lines,
                                          in: NSRange(location: 0, length: lines.count),
                                          parentGroup: nil))
        let directives = try #require(step.subdirectives() as? [LDrawDirective])
        return try #require(directives.first)
    }

    private func expectGenericAndVerbatim(_ line: String,
                                          sourceLocation: SourceLocation = #_sourceLocation) throws {
        let directive = try parse(line)

        #expect(directive.isMember(of: LPubCommand.self),
                "\(line) should stay a generic LPub command",
                sourceLocation: sourceLocation)
        #expect(directive.write() == line, sourceLocation: sourceLocation)
    }

    // MARK: - BEGIN, DIVIDER, END

    @Test("The three lines of a group are read", arguments: [
        ("0 !LPUB MULTI_STEP BEGIN", LPubStepGroupLine.begin),
        ("0 !LPUB MULTI_STEP DIVIDER", LPubStepGroupLine.divider),
        ("0 !LPUB MULTI_STEP END", LPubStepGroupLine.end),
    ])
    func groupLines(line: String, kind: LPubStepGroupLine) throws {
        let group = try #require(parse(line) as? LPubStepGroup)

        #expect(group.line == kind)
        #expect(group.write() == line)
    }

    @Test("A new line is written as LPub3D writes it")
    func newLines() {
        #expect(LPubStepGroup(line: .begin).write() == "0 !LPUB MULTI_STEP BEGIN")
        #expect(LPubStepGroup(line: .divider).write() == "0 !LPUB MULTI_STEP DIVIDER")
        #expect(LPubStepGroup(line: .end).write() == "0 !LPUB MULTI_STEP END")
        #expect(LPubStepGroup(line: .divider).line == .divider)
    }

    @Test("Any other MULTI_STEP line is not one of the three")
    func otherLines() throws {
        try expectGenericAndVerbatim("0 !LPUB MULTI_STEP BEGIN NOW")
        try expectGenericAndVerbatim("0 !LPUB MULTI_STEP START")
        try expectGenericAndVerbatim("0 !LPUB MULTI_STEP")
        try expectGenericAndVerbatim("0 !LPUB MULTI_STEP PLACEMENT LEFT PAGE INSIDE")

        // The same words under CALLOUT are the callout's.
        #expect(try parse("0 !LPUB CALLOUT DIVIDER") is LPubCallout)
    }

    // MARK: - MARGINS

    @Test("A group's margins are read, for the group and for what is in it")
    func margins() throws {
        let whole = try #require(parse("0 !LPUB MULTI_STEP MARGINS GLOBAL 0.5000 0.6500") as? LPubCalloutMargins)

        #expect(whole.branch == .stepGroup)
        #expect(whole.part == .box)
        #expect(whole.scope == .global)
        #expect(abs(whole.margins.width - 0.5) < 1e-9)
        #expect(abs(whole.margins.height - 0.65) < 1e-9)
        #expect(whole.write() == "0 !LPUB MULTI_STEP MARGINS GLOBAL 0.5000 0.6500")

        let list = try #require(parse("0 !LPUB MULTI_STEP PLI MARGINS LOCAL 0.1 0.2") as? LPubCalloutMargins)

        #expect(list.branch == .stepGroup)
        #expect(list.part == .partsList)
        #expect(list.scope == .local)
        #expect(abs(list.margins.height - 0.2) < 1e-9)

        let assembly = try #require(parse("0 !LPUB MULTI_STEP ASSEM MARGINS 0.3 0.4") as? LPubCalloutMargins)

        #expect(assembly.branch == .stepGroup)
        #expect(assembly.part == .assembly)
    }

    @Test("A group has no annotation or page number to keep room around")
    func marginsOfNothing() throws {
        try expectGenericAndVerbatim("0 !LPUB MULTI_STEP ANNOTATE MARGINS 0.1 0.1")
        try expectGenericAndVerbatim("0 !LPUB MULTI_STEP NUMBER MARGINS 0.1 0.1")
    }

    @Test("A callout's margins are still the callout's")
    func calloutMargins() throws {
        let margins = try #require(parse("0 !LPUB CALLOUT MARGINS 0.1 0.1") as? LPubCalloutMargins)

        #expect(margins.branch == .callout)
    }

    // MARK: - SEPARATOR

    @Test("The line between a group's columns is read")
    func separator() throws {
        let line = "0 !LPUB MULTI_STEP SEPARATOR GLOBAL 0.015 #4c4c4c 0.3 0.3"
        let separator = try #require(parse(line) as? LPubCalloutSeparator)

        #expect(separator.branch == .stepGroup)
        #expect(separator.scope == .global)
        #expect(abs(separator.thickness - 0.015) < 1e-9)
        #expect(abs(separator.margins.width - 0.3) < 1e-9)
        #expect(separator.write() == line)
        #expect(separator.browsingDescription().hasPrefix("MULTI_STEP SEPARATOR"))
    }

    @Test("A callout's separator is still the callout's")
    func calloutSeparator() throws {
        let line = "0 !LPUB CALLOUT SEPARATOR GLOBAL 0.015 #4c4c4c 0.1 0.1"
        let separator = try #require(parse(line) as? LPubCalloutSeparator)

        #expect(separator.branch == .callout)
        #expect(separator.browsingDescription().hasPrefix("CALLOUT SEPARATOR"))
    }

    @Test("Text typed over a line changes what it says")
    func retyped() throws {
        let group = try #require(parse("0 !LPUB MULTI_STEP BEGIN") as? LPubStepGroup)

        group.lPubCommandString = "MULTI_STEP END"

        #expect(group.line == .end)
        #expect(group.write() == "0 !LPUB MULTI_STEP END")
    }
}
