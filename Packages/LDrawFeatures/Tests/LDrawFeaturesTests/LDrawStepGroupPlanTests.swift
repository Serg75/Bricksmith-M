//
//  LDrawStepGroupPlanTests.swift
//  LDrawFeaturesTests
//
//  Which steps of a model go on which page: the plan read from a model, the
//  changes a person makes to it, and the pages filled with as many steps as
//  fit.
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

// MARK: - Fixtures

/// Parses the text, so the line gets the class the file would give it.
private func lpub(_ text: String) -> LDrawDirective {
    let lines = ["0 !LPUB " + text, "0 STEP"]
    let step = LDrawStep(lines: lines, in: NSRange(location: 0, length: lines.count), parentGroup: nil)

    return (step!.subdirectives() as! [LDrawDirective])[0]
}

private func brick() -> LDrawPart {
    let part = LDrawPart()
    part.setDisplayName("3001.dat", parse: false, in: nil)
    return part
}

private let begin = "MULTI_STEP BEGIN"
private let divider = "MULTI_STEP DIVIDER"
private let end = "MULTI_STEP END"

/// A model with these steps, in a file of its own. The caller keeps the file.
private func model(in file: LDrawFile, _ steps: [[LDrawDirective]]) -> LDrawModel {
    let model = LDrawMPDModel.model() as! LDrawMPDModel
    model.setModelName("main.ldr")
    file.addSubmodel(model)

    // A new model comes with one empty step, which takes the first lines.
    let first = (model.steps() as! [LDrawStep]).first

    for (index, directives) in steps.enumerated() {
        let step = (index == 0 ? first : nil) ?? model.addStep()
        for directive in directives {
            step.add(directive)
        }
    }
    return model
}

private func pages(_ plan: LDrawStepGroupPlan) -> [[Int]] {
    plan.pages.map { $0.map(\.intValue) }
}

private func plan(_ pages: [[Int]]) -> LDrawStepGroupPlan {
    LDrawStepGroupPlan(pages: pages.map { $0.map { NSNumber(value: $0) } })
}

/// A step with a list 100 wide and an assembly 300 wide, both this tall.
private func slot(_ height: Double) -> LDrawStepGroupSlot {
    LDrawStepGroupSlot(listSize: Size2(width: 100, height: height), blockSize: Size2(width: 300, height: height))
}

/// A page with room for steps 1000 wide and 600 tall. A list and its assembly
/// are 20 apart, two steps 10, and a column line takes 40.
private func measures() -> LDrawStepGroupMeasures {
    LDrawStepGroupMeasures(box: Box2(origin: Point2(x: 0, y: 0), size: Size2(width: 1000, height: 600)),
                           listGap: 20, rowGap: 10, separatorMargin: 15, separatorThickness: 10)
}

// MARK: - Reading

@Suite("The pages of a model's steps")
struct LDrawStepGroupPlanTests {

    @Test("A group is one page with its columns, and every other printed step a page of its own")
    func readsModel() {
        let file = LDrawFile()
        let plan = LDrawStepGroupPlan(model: model(in: file, [
            [brick()],
            [lpub(begin), brick()],
            [brick()],
            [lpub(divider), brick()],
            [lpub(end), brick()],
        ]))

        #expect(pages(plan) == [[1], [2, 1], [1]])
        #expect(plan.stepCount == 5)
        #expect(plan.stepIndexes == [0, 1, 2, 3, 4])
    }

    @Test("A step that holds no part is not counted")
    func skipsEmptySteps() {
        let file = LDrawFile()
        let plan = LDrawStepGroupPlan(model: model(in: file, [
            [lpub(begin), brick()],
            [lpub("PLI CONSTRAIN LOCAL HEIGHT 2")],
            [brick()],
            [lpub(end)],
        ]))

        #expect(pages(plan) == [[2]])
        #expect(plan.stepIndexes == [0, 2])
        #expect(plan.step(atModelIndex: 2) == 1)
        #expect(plan.step(atModelIndex: 1) == NSNotFound)
    }

    @Test("A page knows its steps, and a step its page")
    func findsPages() {
        let made = plan([[1], [2, 1], [1]])

        #expect(made.firstStep(ofPage: 1) == 1)
        #expect(made.stepCount(ofPage: 1) == 3)
        #expect(made.columnCount(ofPage: 1) == 2)
        #expect(made.page(ofStep: 0) == 0)
        #expect(made.page(ofStep: 3) == 1)
        #expect(made.page(ofStep: 4) == 2)
        #expect(made.page(ofStep: 5) == NSNotFound)
        #expect(made.firstStep(ofPage: 3) == NSNotFound)
    }

    @Test("Columns and pages of no steps are left out")
    func dropsEmptyPages() {
        #expect(pages(plan([[0], [2, 0, 1], []])) == [[2, 1]])
    }

    // MARK: - Changing

    @Test("The next step joins the last column, and its page goes when it was alone")
    func bringsNextStepIn() {
        #expect(pages(plan([[2, 1], [1], [1]]).bringingNextStep(intoPage: 0)) == [[2, 2], [1]])
        #expect(pages(plan([[1], [2, 2]]).bringingNextStep(intoPage: 0)) == [[2], [1, 2]])
        #expect(pages(plan([[1], [1, 2]]).bringingNextStep(intoPage: 0)) == [[2], [2]])
        #expect(pages(plan([[1], [2]]).bringingNextStep(intoPage: 1)) == [[1], [2]])
    }

    @Test("The last step taken off gets a page of its own")
    func takesLastStepOff() {
        #expect(pages(plan([[2, 2], [1]]).takingLastStep(offPage: 0)) == [[2, 1], [1], [1]])
        #expect(pages(plan([[2, 1]]).takingLastStep(offPage: 0)) == [[2], [1]])
        #expect(pages(plan([[1], [2]]).takingLastStep(offPage: 0)) == [[1], [2]])
    }

    @Test("The steps of a page are shared out over its columns, the first ones taking the rest")
    func setsColumns() {
        #expect(pages(plan([[7]]).settingColumnCount(2, ofPage: 0)) == [[4, 3]])
        #expect(pages(plan([[4, 3]]).settingColumnCount(3, ofPage: 0)) == [[3, 2, 2]])
        #expect(pages(plan([[4, 3]]).settingColumnCount(1, ofPage: 0)) == [[7]])
        #expect(pages(plan([[2]]).settingColumnCount(5, ofPage: 0)) == [[1, 1]])
        #expect(pages(plan([[2]]).settingColumnCount(0, ofPage: 0)) == [[2]])
    }

    @Test("A page split gives every step a page")
    func splitsPage() {
        #expect(pages(plan([[1], [2, 1], [2]]).splitting(page: 1)) == [[1], [1], [1], [1], [2]])
    }

    @Test("A step starts a new page with the steps after it, keeping their columns")
    func startsPage() {
        #expect(pages(plan([[3, 2]]).startingPage(atStep: 1)) == [[1], [2, 2]])
        #expect(pages(plan([[3, 2]]).startingPage(atStep: 3)) == [[3], [2]])
        #expect(pages(plan([[3, 2]]).startingPage(atStep: 0)) == [[3, 2]])
    }

    @Test("A step starts a new column, and the first step of a column joins the column before")
    func togglesColumn() {
        #expect(pages(plan([[4]]).togglingColumn(atStep: 2)) == [[2, 2]])
        #expect(pages(plan([[2, 2]]).togglingColumn(atStep: 2)) == [[4]])
        #expect(pages(plan([[2, 2]]).togglingColumn(atStep: 0)) == [[2, 2]])
    }

    @Test("A step gets a page of its own, between the steps before and after it")
    func givesOwnPage() {
        #expect(pages(plan([[3, 2]]).givingOwnPage(toStep: 1)) == [[1], [1], [1, 2]])
        #expect(pages(plan([[3, 2]]).givingOwnPage(toStep: 0)) == [[1], [2, 2]])
        #expect(pages(plan([[3, 2]]).givingOwnPage(toStep: 4)) == [[3, 1], [1]])
        #expect(pages(plan([[1], [2]]).givingOwnPage(toStep: 0)) == [[1], [2]])
    }

    @Test("The first step of each column starts it")
    func tellsColumnStarts() {
        let made = plan([[2, 1], [1]])

        #expect(made.stepStartsColumn(0))
        #expect(made.stepStartsColumn(1) == false)
        #expect(made.stepStartsColumn(2))
        #expect(made.stepStartsColumn(3))
        #expect(made.stepStartsColumn(9) == false)
    }

    @Test("A changed plan keeps the places of its steps in the model")
    func keepsStepIndexes() {
        let file = LDrawFile()
        let read = LDrawStepGroupPlan(model: model(in: file, [[brick()], [], [brick()]]))

        #expect(read.bringingNextStep(intoPage: 0).stepIndexes == [0, 2])
    }

    // MARK: - Filling

    @Test("Steps fit while their column is no taller than the page")
    func fitsByHeight() {
        // 3 x 190 and two gaps of 10 are 590.
        #expect(LDrawStepGroupPlan.columns([3], fitFor: [slot(190), slot(190), slot(190)], measures: measures()))
        let tooTall = [slot(190), slot(190), slot(205)]

        #expect(LDrawStepGroupPlan.columns([3], fitFor: tooTall, measures: measures()) == false)
    }

    @Test("Columns fit while they and the lines between them are no wider than the page")
    func fitsByWidth() {
        let steps = [slot(100), slot(100), slot(100)]

        // A column is 420 wide, and a line takes 40: two are 880, three 1340.
        #expect(LDrawStepGroupPlan.columns([2, 1], fitFor: steps, measures: measures()))
        #expect(LDrawStepGroupPlan.columns([1, 1, 1], fitFor: steps, measures: measures()) == false)
    }

    @Test("A page takes steps until the next one does not fit")
    func fillsPages() {
        let steps = [slot(290), slot(290), slot(290), slot(290), slot(290), slot(100)]
        let filled = LDrawStepGroupPlan(fillingPagesWith: steps, measures: measures(), maximumColumns: 2)

        // Two steps fill a column, and two columns a page.
        #expect(pages(filled) == [[2, 2], [2]])
    }

    @Test("With one column a page holds what one column does")
    func fillsOneColumn() {
        let steps = [slot(290), slot(290), slot(290)]
        let filled = LDrawStepGroupPlan(fillingPagesWith: steps, measures: measures(), maximumColumns: 1)

        #expect(pages(filled) == [[2], [1]])
    }

    @Test("Only runs of pages with one step are filled, and the other pages stay")
    func fillsSinglePages() {
        let made = plan([[1], [1], [1, 1], [1], [1], [1]])
        let steps = [slot(290), slot(290), slot(290), slot(290), slot(290), slot(290), slot(290)]
        let filled = made.fillingSinglePages(with: steps, measures: measures(), maximumColumns: 1)

        #expect(pages(filled) == [[2], [1, 1], [2], [1]])
    }

    @Test("Sizes for another number of steps fill nothing")
    func fillsNothingForOtherSteps() {
        let made = plan([[1], [1]])

        let filled = made.fillingSinglePages(with: [slot(100)], measures: measures(), maximumColumns: 2)

        #expect(pages(filled) == [[1], [1]])
    }

    @Test("A step too big for the page gets a page to itself")
    func fillsWithBigStep() {
        let steps = [slot(100), slot(700), slot(100), slot(100)]
        let filled = LDrawStepGroupPlan(fillingPagesWith: steps, measures: measures(), maximumColumns: 2)

        #expect(pages(filled) == [[1], [1], [2]])
    }
}
