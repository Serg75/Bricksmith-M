//
//  LDrawStepPageOrderTests.swift
//  LDrawFeaturesTests
//
//  The order of the instruction pages: a submodel's pages come before the
//  step that first places it, once, with how many copies to build.
//
//  The fixtures build the directives in memory. Their parts name no file, so
//  nothing is loaded from a part library.
//
//  Created by Sergey Slobodenyuk on 2026-12-19.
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

private func placing(_ name: String, in code: Int32) -> LDrawPart {
    let color = LDrawColor()
    color.setColorCode(LDrawColorT(rawValue: code)!)

    let part = placing(name)
    part.setLDrawColor(color)
    return part
}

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

@Suite("The order of the instruction pages")
struct LDrawStepPageOrderTests {

    private func name(_ model: LDrawModel) -> String {
        ((model as! LDrawMPDModel).modelName() as NSString).deletingPathExtension
    }

    /// Each page as "model step", from 1, with "×n" when more than one copy is
    /// built and "for model step" when a step places it.
    private func pages(_ file: LDrawFile) -> [String] {
        LDrawStepPageOrder(file: file).pages.map { page in
            var text = "\(name(page.model)) \(page.stepIndex + 1)"

            if page.buildCount != 1 {
                text += " ×\(page.buildCount)"
            }
            if let placing = page.placingStep, let parent = placing.enclosingModel() {
                let index = (parent.steps() as NSArray).indexOfObjectIdentical(to: placing)

                text += " for \(name(parent)) \(index + 1)"
            }
            return text
        }
    }

    // MARK: - Tests

    @Test("A submodel's pages come before the step that first places it")
    func submodelPagesComeFirst() {
        let file = LDrawFile()
        model("main.ldr", in: file, [[brick()], [brick(), placing("sub.ldr")], [brick()]])
        model("sub.ldr", in: file, [[brick()], [brick()]])

        #expect(pages(file) == ["main 1", "sub 1 for main 2", "sub 2 for main 2", "main 2", "main 3"])
    }

    @Test("A submodel inside a submodel comes first, built once for each copy of what places it")
    func submodelsInsideSubmodels() {
        let file = LDrawFile()
        model("main.ldr", in: file, [[brick()], [placing("seat.ldr"), placing("seat.ldr")]])
        model("seat.ldr", in: file, [[brick()], [placing("pad.ldr"), placing("pad.ldr"), placing("pad.ldr")]])
        model("pad.ldr", in: file, [[brick()]])

        #expect(pages(file) == [
            "main 1",
            "seat 1 ×2 for main 2",
            "pad 1 ×6 for seat 2",
            "seat 2 ×2 for main 2",
            "main 2",
        ])
    }

    @Test("A submodel placed in two steps has its pages once, before the first, for both copies")
    func placedInTwoSteps() {
        let file = LDrawFile()
        model("main.ldr", in: file, [[brick()], [placing("wheel.ldr")], [brick()], [placing("wheel.ldr")]])
        model("wheel.ldr", in: file, [[brick()]])

        #expect(pages(file) == ["main 1", "wheel 1 ×2 for main 2", "main 2", "main 3", "main 4"])
    }

    @Test("A submodel placed by two models has its pages before the first, for every copy")
    func placedByTwoModels() {
        let file = LDrawFile()
        model("main.ldr", in: file, [[placing("front.ldr")], [placing("back.ldr"), placing("back.ldr")]])
        model("front.ldr", in: file, [[placing("wheel.ldr"), placing("wheel.ldr")]])
        model("back.ldr", in: file, [[placing("wheel.ldr")]])
        model("wheel.ldr", in: file, [[brick()]])

        #expect(pages(file) == [
            "wheel 1 ×4 for front 1",
            "front 1 for main 1",
            "main 1",
            "back 1 ×2 for main 2",
            "main 2",
        ])
    }

    @Test("A step that holds nothing has no page, and the steps after keep their numbers")
    func stepsThatHoldNothing() {
        let file = LDrawFile()
        let main = model("main.ldr", in: file, [[brick()], [lpub("PLI SHOW FALSE")], [], [brick()], []])
        let order = LDrawStepPageOrder(file: file)

        #expect(pages(file) == ["main 1", "main 4"])
        #expect(order.indexOfPage(showing: main[3]) == 1)
        #expect(order.indexOfPage(showing: main[1]) == NSNotFound)
        #expect(order.indexOfPage(showing: nil) == NSNotFound)
    }

    @Test("A called-out submodel gets pages like any other")
    func calledOutSubmodel() {
        let file = LDrawFile()
        model("main.ldr", in: file, [
            [brick()],
            [brick(), lpub("CALLOUT BEGIN"), placing("door.ldr"), placing("door.ldr"), lpub("CALLOUT END")],
        ])
        model("door.ldr", in: file, [[brick()], [brick()]])

        #expect(pages(file) == ["main 1", "door 1 ×2 for main 2", "door 2 ×2 for main 2", "main 2"])
    }

    @Test("A submodel nothing places has no pages")
    func unplacedSubmodel() {
        let file = LDrawFile()
        model("main.ldr", in: file, [[brick()]])
        model("spare.ldr", in: file, [[brick()], [placing("inner.ldr")]])
        model("inner.ldr", in: file, [[brick()]])

        #expect(pages(file) == ["main 1"])
    }

    @Test("A submodel placed only where its parts do not count has no pages")
    func submodelsThatAreNotBuilt() {
        let file = LDrawFile()
        model("main.ldr", in: file, [
            [lpub("PART BEGIN IGN"), placing("picture.ldr"), lpub("PART END"), brick()],
            [lpub("PLI BEGIN IGN"), placing("built.ldr"), lpub("PLI END")],
        ])
        model("picture.ldr", in: file, [[brick()]])
        model("built.ldr", in: file, [[brick()]])

        #expect(pages(file) == ["main 1", "built 1 for main 2", "main 2"])
    }

    @Test("A step with only a hose, or with a part inside a texture, has a page")
    func hosesAndTextures() {
        let file = LDrawFile()
        let texture = LDrawTexture()

        texture.add(brick() as LDrawDirective)
        model("main.ldr", in: file, [[LDrawLSynth()], [texture]])

        #expect(pages(file) == ["main 1", "main 2"])
    }

    @Test("A model that places itself ends")
    func loop() {
        let file = LDrawFile()
        model("main.ldr", in: file, [[brick(), placing("a.ldr")]])
        model("a.ldr", in: file, [[brick(), placing("b.ldr")]])
        model("b.ldr", in: file, [[brick(), placing("a.ldr"), placing("main.ldr")]])

        #expect(pages(file) == ["b 1 for a 1", "a 1 for main 1", "main 1"])
    }

    @Test("A page knows the color its model is first placed in, also through the models around it")
    func placedColors() {
        let file = LDrawFile()
        model("main.ldr", in: file, [
            [placing("bumper.ldr", in: 14), placing("plain.ldr", in: 16)],
            [placing("bumper.ldr", in: 4)],
        ])
        model("bumper.ldr", in: file, [[brick()], [placing("inner.ldr", in: 16), placing("light.ldr", in: 1)]])
        model("inner.ldr", in: file, [[brick()]])
        model("light.ldr", in: file, [[brick()]])
        model("plain.ldr", in: file, [[brick()]])

        let colors = LDrawStepPageOrder(file: file).pages.map { page in
            "\(name(page.model)) \(page.placedColor.map { "\($0.colorCode().rawValue)" } ?? "none")"
        }

        #expect(colors == [
            "bumper 14", "inner 14", "light 1", "bumper 14", "plain none", "main none", "main none",
        ])
    }

    @Test("No file and an empty file have no pages")
    func nothingToShow() {
        #expect(LDrawStepPageOrder(file: nil).pages.isEmpty)
        #expect(LDrawStepPageOrder(file: LDrawFile()).pages.isEmpty)
    }
}

extension StepPartListStaticSettings {

    @Suite("The parts lists of the instruction pages", .serialized)
    final class LDrawStepPageListTests {

        deinit {
            LDrawStepPartList.setIncludesSubmodels(false)
            LDrawStepPartList.setListsCalledOutSubmodels(false)
        }

        private func names(_ step: LDrawStep) -> [String] {
            LDrawStepPartList.entries(forStep: step).map { "\($0.quantity) \($0.partName)" }
        }

        /// The parts on every page, once for each copy built. A row for a
        /// submodel is no part.
        private func partsOnPages(_ file: LDrawFile) -> Int {
            LDrawStepPageOrder(file: file).pages.reduce(0) { sum, page in
                let parts = LDrawStepPartList.entries(forStep: page.step).reduce(0) { count, entry in
                    count + (entry.isSubmodel ? 0 : Int(entry.quantity))
                }

                return sum + parts * Int(page.buildCount)
            }
        }

        private func partsUsed(_ file: LDrawFile) -> Int {
            LDrawPartUsage(file: file).copies.filter { $0.isCounted }.count
        }

        @Test("The parts of every page, for each copy built, are the parts the file uses")
        func pagesAgreeWithTheUsage() {
            LDrawStepPartList.setIncludesSubmodels(true)

            let file = LDrawFile()
            model("main.ldr", in: file, [
                [brick(), placing("seat.ldr"), placing("seat.ldr")],
                [lpub("PLI BEGIN IGN"), placing("frame.ldr"), brick(), lpub("PLI END")],
                [lpub("PART BEGIN IGN"), placing("picture.ldr"), lpub("PART END"), brick(), placing("seat.ldr")],
            ])
            model("seat.ldr", in: file, [[brick(), brick()], [placing("pad.ldr"), placing("pad.ldr")]])
            model("pad.ldr", in: file, [[brick()], [], [brick()]])
            model("frame.ldr", in: file, [[brick(), placing("pad.ldr")]])
            model("picture.ldr", in: file, [[brick()]])
            model("spare.ldr", in: file, [[brick()]])

            #expect(partsUsed(file) == 23)
            #expect(partsOnPages(file) == 23)
        }

        @Test("A submodel's own list has its parts in the color the submodel is placed in")
        func listsTakeThePlacedColor() {
            LDrawStepPartList.setIncludesSubmodels(true)

            let file = LDrawFile()
            model("main.ldr", in: file, [[placing("bumper.ldr", in: 14)]])
            let steps = model("bumper.ldr", in: file, [
                [placing("2431.dat", in: 16), placing("3024.dat", in: 0), placing("inner.ldr", in: 16)],
            ])
            model("inner.ldr", in: file, [[brick()]])

            func colors() -> [String] {
                LDrawStepPartList.entries(forStep: steps[0])
                    .map { "\($0.partName) \($0.color?.colorCode().rawValue ?? -1)" }.sorted()
            }

            #expect(colors() == ["2431.dat 16", "3024.dat 0", "inner.ldr 16"])

            for page in LDrawStepPageOrder(file: file).pages {
                page.model.setPlacedColor(page.placedColor)
            }

            #expect(colors() == ["2431.dat 14", "3024.dat 0", "inner.ldr 14"])
        }

        @Test("A callout on a submodel's page shows what it calls out in the color the submodel is placed in")
        func calloutsTakeThePlacedColor() throws {
            LDrawStepPartList.setIncludesSubmodels(true)

            let file = LDrawFile()
            let steps = model("bumper.ldr", in: file, [
                [
                    lpub("CALLOUT BEGIN"),
                    placing("inner.ldr", in: 16),
                    placing("inner.ldr", in: 14),
                    lpub("CALLOUT END"),
                ],
            ])
            model("inner.ldr", in: file, [[brick()]])

            let yellow = placing("any.dat", in: 14).lDrawColor()
            let bumper = try #require(steps[0].enclosingModel())

            bumper.setPlacedColor(yellow)

            let callout = try #require(LDrawStepCallout.callouts(forStep: steps[0]).first)

            // The two are the same color there, so they share a row.
            #expect(callout.entries.map { $0.color?.colorCode().rawValue } == [14])
            #expect(callout.entries.first?.quantity == 2)
        }

        @Test("A called-out submodel is a row of the step that places it, and its parts are on its own pages")
        func calledOutSubmodelIsARow() {
            LDrawStepPartList.setIncludesSubmodels(true)
            LDrawStepPartList.setListsCalledOutSubmodels(true)

            let file = LDrawFile()
            let main = model("main.ldr", in: file, [
                [brick(), lpub("CALLOUT BEGIN"), placing("door.ldr"), placing("door.ldr"), lpub("CALLOUT END")],
            ])
            model("door.ldr", in: file, [[brick()], [brick(), brick()]])

            #expect(names(main[0]).sorted() == ["1 3001.dat", "2 door.ldr"])
            #expect(partsUsed(file) == 7)
            #expect(partsOnPages(file) == 7)
        }

        @Test("Left as it is, a called-out submodel is no row")
        func calledOutSubmodelIsNoRow() {
            LDrawStepPartList.setIncludesSubmodels(true)

            let file = LDrawFile()
            let main = model("main.ldr", in: file, [
                [brick(), lpub("CALLOUT BEGIN"), placing("door.ldr"), lpub("CALLOUT END")],
            ])
            model("door.ldr", in: file, [[brick()]])

            #expect(names(main[0]).contains("1 door.ldr") == false)
        }

        @Test("A step on display has a callout's box only while called-out submodels are no rows")
        func calledOutSubmodelHasNoBoxWhenItIsARow() throws {
            let file = LDrawFile()
            let main = model("main.ldr", in: file, [
                [brick(), lpub("CALLOUT BEGIN"), placing("door.ldr"), lpub("CALLOUT END")],
            ])
            model("door.ldr", in: file, [[brick()]])

            let shown = try #require(main[0].enclosingDirective() as? LDrawModel)

            shown.setStepDisplay(true)
            shown.setMaximumStepIndexForStepDisplay(0)
            #expect(LDrawStepCallout.callouts(forVisibleStepOf: shown).count == 1)

            LDrawStepPartList.setListsCalledOutSubmodels(true)
            #expect(LDrawStepCallout.callouts(forVisibleStepOf: shown).isEmpty)
        }
    }
}
