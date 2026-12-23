//
//  LDrawStepGroupEditTests.swift
//  LDrawStepEditingTests
//
//  The lines an edit writes to put a model's steps on the pages of a plan.
//
//  The fixtures build the directives in memory. Their parts name no file, so
//  nothing is loaded from a part library.
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//

import Testing
import Foundation
import LDrawCore
import LDrawFeatures
import LDrawStepEditing

// MARK: - Fixtures

private final class ApplyingHost: NSObject, LDrawStepCalloutEditHost {

    func add(_ newDirective: LDrawDirective, toParent parent: LDrawContainer, at index: Int) {
        parent.insert(newDirective, at: index)
    }

    func delete(_ doomedDirective: LDrawDirective) {
        doomedDirective.enclosingDirective()?.remove(doomedDirective)
    }

    func preserveDirectiveState(_ directive: LDrawDirective) {
    }
}

private let begin = "0 !LPUB MULTI_STEP BEGIN"
private let divider = "0 !LPUB MULTI_STEP DIVIDER"
private let end = "0 !LPUB MULTI_STEP END"
private let brick = "1 4 0 0 0 1 0 0 0 1 0 0 0 1 3001.dat"

/// A model with a step for each list of lines, in a file of its own.
private struct GroupFixture {

    let file = LDrawFile()
    let model = LDrawMPDModel.model() as! LDrawMPDModel

    init(_ steps: [[String]]) {
        model.setModelName("main.ldr")
        file.addSubmodel(model)

        // A new model comes with one empty step, which takes the first lines.
        let first = (model.steps() as! [LDrawStep]).first

        for (index, lines) in steps.enumerated() {
            let step = (index == 0 ? first : nil) ?? model.addStep()
            for line in lines {
                step.add(GroupFixture.parsed(line))
            }
        }
    }

    /// Parses the text, so the line gets the class the file would give it.
    static func parsed(_ text: String) -> LDrawDirective {
        let lines = [text, "0 STEP"]
        let step = LDrawStep(lines: lines, in: NSRange(location: 0, length: lines.count), parentGroup: nil)

        return (step!.subdirectives() as! [LDrawDirective])[0]
    }

    /// The lines of each step, as the file writes them.
    var lines: [[String]] {
        (model.steps() as! [LDrawStep]).map { step in
            (step.subdirectives() as! [LDrawDirective]).map { $0.write() }
        }
    }

    var pages: [[Int]] {
        LDrawStepGroupPlan(model: model).pages.map { $0.map(\.intValue) }
    }

    /// Gives the model these pages. False when nothing was changed.
    @discardableResult
    func give(_ pages: [[Int]]) -> Bool {
        let plan = LDrawStepGroupPlan(model: model).plan(pages: pages.map { $0.map { NSNumber(value: $0) } })

        return LDrawStepGroupEdit.edit(giving: model, plan: plan).apply(host: ApplyingHost())
    }
}

// MARK: - Tests

@Suite("Writing the steps of a page")
struct LDrawStepGroupEditTests {

    @Test("A page of several steps gets a BEGIN in its first step and an END at the top of the step after its last")
    func writesGroup() {
        let fixture = GroupFixture([[brick], [brick], [brick], [brick]])

        #expect(fixture.give([[1], [2], [1]]))
        #expect(fixture.lines == [[brick], [begin, brick], [brick], [end, brick]])
        #expect(fixture.pages == [[1], [2], [1]])
    }

    @Test("A page that ends the model gets a new last step for its END")
    func addsLastStep() {
        let fixture = GroupFixture([[brick], [brick]])

        #expect(fixture.give([[2]]))
        #expect(fixture.lines == [[begin, brick], [brick], [end]])
        #expect(fixture.pages == [[2]])
    }

    @Test("The last step is used again when it holds no part")
    func usesEmptyLastStep() {
        let fixture = GroupFixture([[begin, brick], [brick], [end]])

        #expect(fixture.give([[1], [1]]))
        #expect(fixture.lines == [[brick], [brick], []])

        #expect(fixture.give([[2]]))
        #expect(fixture.lines == [[begin, brick], [brick], [end]])
    }

    @Test("A column after the first starts with a DIVIDER, written where an END would be")
    func writesColumns() {
        let fixture = GroupFixture([[brick], [brick], [brick], [brick]])

        #expect(fixture.give([[2, 1], [1]]))
        #expect(fixture.lines == [[begin, brick], [brick], [divider, brick], [end, brick]])
        #expect(fixture.pages == [[2, 1], [1]])
    }

    @Test("Where a page follows another, its BEGIN comes after the END of the page before")
    func ordersEndAndBegin() {
        let fixture = GroupFixture([[brick], [brick], [brick], [brick]])

        #expect(fixture.give([[2], [2]]))
        #expect(fixture.lines == [[begin, brick], [brick], [end, begin, brick], [brick], [end]])
        #expect(fixture.pages == [[2], [2]])
    }

    @Test("A BEGIN goes after the END of the page before, with a line of the step above that END too")
    func beginAfterEndBelowOwnLine() {
        let local = "0 !LPUB ASSEM MODEL_SCALE LOCAL 0.9000"
        let fixture = GroupFixture([[begin, brick], [brick], [local, end, brick], [brick]])

        #expect(fixture.give([[2], [2]]))
        #expect(fixture.lines == [[begin, brick], [brick], [local, end, begin, brick], [brick], [end]])
        #expect(fixture.pages == [[2], [2]])
    }

    @Test("A BEGIN goes after the lines for every step that open a file")
    func keepsGlobalLinesFirst() {
        let global = "0 !LPUB PAGE BACKGROUND GLOBAL COLOR \"#ffffff\""
        let local = "0 !LPUB PLI CONSTRAIN LOCAL HEIGHT 2"
        let fixture = GroupFixture([[global, local, brick], [brick]])

        #expect(fixture.give([[2]]))
        #expect(fixture.lines == [[global, begin, local, brick], [brick], [end]])
    }

    @Test("A page of one step has no lines, and a group taken apart loses its own")
    func removesGroup() {
        let fixture = GroupFixture([[begin, brick], [brick], [divider, brick], [end, brick]])

        #expect(fixture.give([[1], [1], [1], [1]]))
        #expect(fixture.lines == [[brick], [brick], [brick], [brick]])
    }

    @Test("A page the plan leaves alone keeps its lines, where ever they stand")
    func keepsUnchangedPages() {
        // The first group's END is written after its last step's parts.
        let fixture = GroupFixture([[begin, brick], [brick, end], [brick], [brick], [begin, brick], [end]])

        #expect(fixture.pages == [[2], [1], [1], [1]])
        #expect(fixture.give([[2], [2], [1]]))
        #expect(fixture.lines == [[begin, brick], [brick, end], [begin, brick], [brick], [end, begin, brick], [end]])
        #expect(fixture.pages == [[2], [2], [1]])
    }

    @Test("A step with no part between two steps of a page stays in it")
    func skipsUnprintedSteps() {
        let local = "0 !LPUB PLI CONSTRAIN LOCAL HEIGHT 2"
        let fixture = GroupFixture([[brick], [local], [brick], [brick]])

        #expect(fixture.give([[2], [1]]))
        #expect(fixture.lines == [[begin, brick], [local], [brick], [end, brick]])
        #expect(fixture.pages == [[2], [1]])
    }

    @Test("Nothing is written for the pages the model has, or for a plan of another model")
    func writesNothing() {
        let fixture = GroupFixture([[begin, brick], [brick], [end, brick]])
        let same = LDrawStepGroupEdit.edit(giving: fixture.model, plan: LDrawStepGroupPlan(model: fixture.model))
        let other = LDrawStepGroupEdit.edit(giving: fixture.model, plan: LDrawStepGroupPlan(pages: [[2]]))

        #expect(same.isEmpty)
        #expect(same.apply(host: ApplyingHost()) == false)
        #expect(other.isEmpty)
        #expect(fixture.lines == [[begin, brick], [brick], [end, brick]])
    }

    @Test("A page can grow by a step and shrink back")
    func growsAndShrinks() {
        let fixture = GroupFixture([[begin, brick], [brick], [end, brick], [brick]])
        let plan = LDrawStepGroupPlan(model: fixture.model)
        let grown = plan.bringingNextStep(intoPage: 0)

        #expect(LDrawStepGroupEdit.edit(giving: fixture.model, plan: grown).apply(host: ApplyingHost()))
        #expect(fixture.lines == [[begin, brick], [brick], [brick], [end, brick]])

        let shrunk = LDrawStepGroupPlan(model: fixture.model).takingLastStep(offPage: 0)

        #expect(LDrawStepGroupEdit.edit(giving: fixture.model, plan: shrunk).apply(host: ApplyingHost()))
        #expect(fixture.lines == [[begin, brick], [brick], [end, brick], [brick]])
    }
}
