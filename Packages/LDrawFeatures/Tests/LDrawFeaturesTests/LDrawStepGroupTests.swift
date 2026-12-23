//
//  LDrawStepGroupTests.swift
//  LDrawFeaturesTests
//
//  The steps a file prints together on one page: which steps a MULTI_STEP
//  group holds, the page it gets in the page order, its number in the book,
//  and where its steps go on the page.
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

private func placing(_ name: String) -> LDrawPart {
    let part = LDrawPart()
    part.setDisplayName(name, parse: false, in: nil)
    return part
}

private func brick() -> LDrawPart {
    placing("3001.dat")
}

private let begin = "MULTI_STEP BEGIN"
private let divider = "MULTI_STEP DIVIDER"
private let end = "MULTI_STEP END"

/// Adds a model with these steps to the file. The first model added is the one
/// the instructions build.
@discardableResult
private func model(_ name: String, in file: LDrawFile, _ steps: [[LDrawDirective]]) -> [LDrawStep] {
    let model = LDrawMPDModel.model() as! LDrawMPDModel
    model.setModelName(name)
    file.addSubmodel(model)

    // A new model comes with one empty step, which takes the first ones.
    let first = (model.steps() as! [LDrawStep]).first

    return steps.enumerated().map { index, directives in
        let step = (index == 0 ? first : nil) ?? model.addStep()
        for directive in directives {
            step.add(directive)
        }
        return step
    }
}

/// The steps as their places in the model, from 1.
private func numbers(_ steps: [LDrawStep]) -> [Int] {
    steps.map { step in
        (step.enclosingModel()!.steps() as NSArray).indexOfObjectIdentical(to: step) + 1
    }
}

// MARK: - The groups of a model

@Suite("The steps printed on one page")
struct LDrawStepGroupTests {

    @Test("A group holds the steps from its BEGIN to its END, which is written after the last STEP line")
    func stepsOfGroup() throws {
        let file = LDrawFile()
        let steps = model("main.ldr", in: file, [
            [brick()],
            [lpub(begin), brick()],
            [brick()],
            [brick()],
            [lpub(end), brick()],
        ])
        let groups = LDrawStepGroup.groups(of: steps[0].enclosingModel())
        let group = try #require(groups.first)

        #expect(groups.count == 1)
        #expect(numbers(group.steps) == [2, 3, 4])
        #expect(group.firstStepIndex == 1)
        #expect(group.lastStepIndex == 3)
        #expect(group.stepIndexes == [1, 2, 3])
        #expect(group.columns.map(numbers) == [[2, 3, 4]])
        #expect(group.model === steps[0].enclosingModel())
    }

    @Test("A step after a DIVIDER starts a new column")
    func columns() throws {
        let file = LDrawFile()
        let steps = model("main.ldr", in: file, [
            [lpub(begin), brick()],
            [brick()],
            [lpub(divider), brick()],
            [lpub(divider), brick()],
            [brick()],
            [lpub(end)],
        ])
        let group = try #require(LDrawStepGroup.groups(of: steps[0].enclosingModel()).first)

        #expect(group.columns.map(numbers) == [[1, 2], [3], [4, 5]])
    }

    @Test("A step that holds nothing is not printed, and does not start a column of its own")
    func emptySteps() throws {
        let file = LDrawFile()
        let steps = model("main.ldr", in: file, [
            [lpub(begin), brick()],
            [lpub(divider)],
            [brick()],
            [lpub("PLI SHOW LOCAL FALSE")],
            [brick()],
            [lpub(end)],
        ])
        let group = try #require(LDrawStepGroup.groups(of: steps[0].enclosingModel()).first)

        #expect(numbers(group.steps) == [1, 3, 5])
        #expect(group.columns.map(numbers) == [[1], [3, 5]])
        #expect(group.stepIndexes == [0, 2, 4])
    }

    @Test("A group that prints no step is no group")
    func nothingPrinted() {
        let file = LDrawFile()
        let steps = model("main.ldr", in: file, [
            [brick()],
            [lpub(begin)],
            [lpub(end), brick()],
        ])

        #expect(LDrawStepGroup.groups(of: steps[0].enclosingModel()).isEmpty)
    }

    @Test("One group can follow another, and a group with no END runs to the end of the model")
    func groupsInARow() {
        let file = LDrawFile()
        let steps = model("main.ldr", in: file, [
            [lpub(begin), brick()],
            [brick()],
            [lpub(end), lpub(begin), brick()],
            [brick()],
            [lpub(end), brick()],
            [lpub(begin), brick()],
            [brick()],
        ])
        let groups = LDrawStepGroup.groups(of: steps[0].enclosingModel())

        #expect(groups.map { numbers($0.steps) } == [[1, 2], [3, 4], [6, 7]])
    }

    @Test("An END written before the STEP line counts that step in")
    func endBeforeStepLine() {
        let file = LDrawFile()
        let steps = model("main.ldr", in: file, [
            [lpub(begin), brick()],
            [brick(), lpub(end)],
            [brick()],
        ])
        let groups = LDrawStepGroup.groups(of: steps[0].enclosingModel())

        #expect(groups.map { numbers($0.steps) } == [[1, 2]])
    }

    @Test("A step knows its group, and a step on a page of its own has none")
    func groupOfStep() {
        let file = LDrawFile()
        let steps = model("main.ldr", in: file, [
            [brick()],
            [lpub(begin), brick()],
            [brick()],
            [lpub(end), brick()],
        ])

        #expect(LDrawStepGroup.group(of: steps[0]) == nil)
        #expect(LDrawStepGroup.group(of: steps[3]) == nil)
        #expect(LDrawStepGroup.group(of: nil) == nil)
        #expect(numbers(LDrawStepGroup.group(of: steps[2])?.steps ?? []) == [2, 3])
    }

    @Test("A step's own lines start after the END or DIVIDER of the page before")
    func ownLinesStart() {
        let file = LDrawFile()
        let local = "PLI CONSTRAIN LOCAL HEIGHT 2"
        let steps = model("main.ldr", in: file, [
            [lpub(begin), brick()],
            [lpub(end), lpub(begin), brick()],
            [lpub(local), lpub(divider), lpub(local), brick()],
            [brick(), lpub(end)],
            [lpub(local), brick()],
        ])

        #expect(steps.map { LDrawStepGroup.indexAfterPageBefore(in: $0) } == [0, 1, 2, 0, 0])
        #expect(LDrawStepGroup.indexAfterPageBefore(in: nil) == 0)
    }

    // MARK: - The page order

    private func name(_ model: LDrawModel) -> String {
        ((model as! LDrawMPDModel).modelName() as NSString).deletingPathExtension
    }

    /// Each page as "model first-last".
    private func pages(_ file: LDrawFile) -> [String] {
        LDrawStepPageOrder(file: file).pages.map { page in
            let first = page.stepIndex + 1
            let last = page.lastStepIndex + 1

            return "\(name(page.model)) " + (first == last ? "\(first)" : "\(first)-\(last)")
        }
    }

    @Test("A group has one page, with all its steps")
    func groupPage() throws {
        let file = LDrawFile()
        let steps = model("main.ldr", in: file, [
            [brick()],
            [lpub(begin), brick()],
            [brick()],
            [lpub(end), brick()],
        ])
        let order = LDrawStepPageOrder(file: file)

        #expect(pages(file) == ["main 1", "main 2-3", "main 4"])
        #expect(order.pages[1].steps == [steps[1], steps[2]])
        #expect(order.pages[1].step === steps[1])
        #expect(order.pages[1].group != nil)
        #expect(order.pages[0].group == nil)
        #expect(order.pages[0].steps == [steps[0]])
        #expect(order.indexOfPage(showing: steps[1]) == 1)
        #expect(order.indexOfPage(showing: steps[2]) == 1)
        #expect(order.indexOfPage(showing: steps[3]) == 2)
    }

    @Test("The pages of a submodel a group places come before the group's page")
    func submodelBeforeGroup() {
        let file = LDrawFile()
        model("main.ldr", in: file, [
            [lpub(begin), brick()],
            [placing("sub.ldr")],
            [brick()],
            [lpub(end), brick()],
        ])
        model("sub.ldr", in: file, [[lpub(begin), brick()], [brick()], [lpub(end)]])

        #expect(pages(file) == ["sub 1-2", "main 1-3", "main 4"])
    }

    // MARK: - The page numbers

    @Test("The steps of a group share a page number, and the next page follows on")
    func groupNumber() {
        let file = LDrawFile()
        let steps = model("main.ldr", in: file, [
            [brick()],
            [lpub(begin), brick()],
            [brick()],
            [lpub(end), brick()],
        ])
        let book = LDrawStepPageNumbers(file: file)
        let numbers = steps.map { step in book.pages(showing: step).map(\.number) }

        // The last step is also on the page of the finished model.
        #expect(numbers == [[1], [2], [2], [3, 4]])
    }

    @Test("A submodel placed inside a group is numbered before the group")
    func submodelNumberedFirst() {
        let file = LDrawFile()
        let main = model("main.ldr", in: file, [
            [lpub(begin), brick()],
            [placing("sub.ldr")],
            [lpub(end), brick()],
        ])
        let sub = model("sub.ldr", in: file, [[brick()], [brick()]])
        let book = LDrawStepPageNumbers(file: file)

        #expect(sub.map { book.pages(showing: $0).map(\.number) } == [[1], [2]])
        #expect(book.pages(showing: main[0]).map(\.number) == [3])
        #expect(book.pages(showing: main[1]).map(\.number) == [3])
        #expect(book.pages(showing: main[2]).first?.number == 4)
    }
}

// MARK: - Where the steps go

@Suite("The layout of a page of steps")
struct LDrawStepGroupLayoutTests {

    /// The room LPub3D gives the steps on a 12.048 by 8 inch page at 170 dots
    /// an inch: the page less 0.335 and 0.325 inches all round.
    private let box = Box2(origin: Point2(x: 57, y: 55), size: Size2(width: 1934, height: 1250))

    private func measures(_ box: Box2) -> LDrawStepGroupMeasures {
        LDrawStepGroupMeasures(box: box, listGap: 26, rowGap: 17, separatorMargin: 51, separatorThickness: 3)
    }

    private func slot(list: (Double, Double), block: (Double, Double)) -> LDrawStepGroupSlot {
        LDrawStepGroupSlot(listSize: Size2(width: list.0, height: list.1),
                           blockSize: Size2(width: block.0, height: block.1))
    }

    @Test("Three steps reach from the top of the box to its bottom, with equal room between")
    func threeSteps() {
        let slots = [
            slot(list: (300, 200), block: (800, 300)),
            slot(list: (400, 250), block: (900, 200)),
            slot(list: (350, 100), block: (700, 350)),
        ]
        let lines = LDrawStepGroupLayout.place(columns: [slots], measures: measures(box))

        // 300 + 250 + 350 tall, so 350 to share out between them.
        #expect(lines.isEmpty)
        #expect(slots.map(\.rect.origin.y) == [55, 530, 955])
        #expect(slots[2].rect.origin.y + slots[2].rect.size.height == 1305)
    }

    @Test("Two steps have the same room above, between and below")
    func twoSteps() {
        let slots = [
            slot(list: (300, 200), block: (800, 300)),
            slot(list: (300, 200), block: (800, 300)),
        ]
        LDrawStepGroupLayout.place(columns: [slots], measures: measures(box))

        // 1250 - 600 - 17 leaves 633: 211 for each of the three.
        #expect(slots.map(\.rect.origin.y) == [266, 794])
    }

    @Test("One step sits in the middle")
    func oneStep() {
        let slots = [slot(list: (300, 200), block: (800, 450))]

        LDrawStepGroupLayout.place(columns: [slots], measures: measures(box))

        #expect(slots[0].rect.origin.y == 455)
    }

    @Test("Steps too tall for the box keep their least room and are centered over it")
    func tooTall() {
        let slots = [
            slot(list: (300, 200), block: (800, 500)),
            slot(list: (300, 200), block: (800, 500)),
            slot(list: (300, 200), block: (800, 300)),
        ]
        LDrawStepGroupLayout.place(columns: [slots], measures: measures(box))

        // 1300 + 34 is 84 more than the box.
        #expect(slots.map(\.rect.origin.y) == [13, 530, 1047])
    }

    @Test("The lists are left aligned at the top of their steps, and the assemblies centered beside them")
    func acrossAStep() {
        let slots = [
            slot(list: (300, 200), block: (800, 300)),
            slot(list: (400, 400), block: (900, 200)),
            slot(list: (0, 0), block: (500, 100)),
        ]
        LDrawStepGroupLayout.place(columns: [slots], measures: measures(box))

        // The lists' column is 400 wide, then 26, and the assemblies have the
        // rest: 1508 from 483.
        #expect(slots.map(\.listOrigin.x) == [57, 57, 57])
        #expect(slots.map(\.listOrigin.y) == slots.map(\.rect.origin.y))
        #expect(slots.map(\.blockOrigin.x) == [837, 787, 987])

        // A short list is at the top beside a tall assembly, and a short
        // assembly is in the middle beside a tall list.
        #expect(slots[0].blockOrigin.y == slots[0].rect.origin.y)
        #expect(slots[1].blockOrigin.y == slots[1].rect.origin.y + 100)
    }

    @Test("A column with no list gives its whole width to the assemblies")
    func noLists() {
        let slots = [slot(list: (0, 0), block: (934, 300))]

        LDrawStepGroupLayout.place(columns: [slots], measures: measures(box))

        #expect(slots[0].blockOrigin.x == 557)
    }

    @Test("Columns share the spare width, with a line as tall as the box between them")
    func twoColumns() {
        let left = [slot(list: (300, 200), block: (400, 300))]
        let right = [slot(list: (200, 200), block: (500, 300))]
        let data = LDrawStepGroupLayout.place(columns: [left, right], measures: measures(box))
        let lines = data.withUnsafeBytes { Array($0.bindMemory(to: Box2.self)) }

        // 326 + 400 and 226 + 500 with 105 between leave 377 to share.
        #expect(left[0].rect.size.width == 914.5)
        #expect(right[0].rect.size.width == 914.5)
        #expect(left[0].blockOrigin.x == 477.25)
        #expect(right[0].listOrigin.x == 1076.5)

        #expect(lines.count == 1)
        #expect(lines[0].origin.x == 1022.5)
        #expect(lines[0].size.width == 3)
        #expect(lines[0].origin.y == 55)
        #expect(lines[0].size.height == 1250)
    }

    @Test("Columns too wide for the box are centered over it")
    func tooWide() {
        let narrow = Box2(origin: Point2(x: 100, y: 0), size: Size2(width: 1000, height: 500))
        let left = [slot(list: (0, 0), block: (600, 300))]
        let right = [slot(list: (0, 0), block: (600, 300))]

        LDrawStepGroupLayout.place(columns: [left, right], measures: measures(narrow))

        // 1305 wide in a box of 1000.
        #expect(left[0].blockOrigin.x == -52.5)
        #expect(right[0].blockOrigin.x == 652.5)
    }

    @Test("No columns, no lines")
    func nothing() {
        #expect(LDrawStepGroupLayout.place(columns: [], measures: measures(box)).isEmpty)
    }
}
