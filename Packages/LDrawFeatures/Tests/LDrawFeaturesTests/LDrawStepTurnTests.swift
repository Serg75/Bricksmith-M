//
//  LDrawStepTurnTests.swift
//  LDrawFeaturesTests
//
//  Which steps are seen turned from the step before, and where their sign
//  goes on the page.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//

import Testing
import Foundation
import LDrawCore
import LDrawFeatures

extension StepPartListStaticSettings {

    @Suite("Turned steps", .serialized)
    final class LDrawStepTurnTests {

        deinit {
            LDrawStepPartList.setEnabled(false)
            LDrawStepPartList.setUsesLPubScale(false)
            LDrawStepPartList.setShowsStepNumbers(false)
            LDrawStepPartList.setShowsTurnSigns(false)
        }

        // MARK: - Fixtures

        /// Parses the text, so the line gets the class the file would give it.
        private func lpub(_ text: String) -> LDrawDirective {
            let lines = ["0 !LPUB " + text, "0 STEP"]
            let step = LDrawStep(lines: lines, in: NSRange(location: 0, length: lines.count), parentGroup: nil)

            return (step!.subdirectives() as! [LDrawDirective])[0]
        }

        private struct Step {
            var rotation: String?
            var lines: [String] = []
            var hasPart = true
        }

        /// A model with these steps, each with its ROTSTEP and its lines. The
        /// caller keeps the file.
        private func model(_ steps: [Step]) -> (file: LDrawFile, model: LDrawMPDModel) {
            let file = LDrawFile()
            let model = LDrawMPDModel.model() as! LDrawMPDModel
            model.setModelName("main.ldr")
            file.addSubmodel(model)

            // A new model comes with one empty step, which takes the first lines.
            let first = (model.steps() as! [LDrawStep]).first

            for (index, content) in steps.enumerated() {
                let step = (index == 0 ? first : nil) ?? model.addStep()

                for line in content.lines {
                    step.add(lpub(line))
                }
                if content.hasPart {
                    let part = LDrawPart()
                    part.setDisplayName("3001.dat", parse: false, in: nil)
                    step.add(part as LDrawDirective)
                }
                if let rotation = content.rotation {
                    #expect(step.parseRotationStep(fromLine: "0 ROTSTEP " + rotation))
                }
            }
            model.setStepDisplay(true)
            return (file, model)
        }

        private func turns(_ steps: [Step]) -> [Bool] {
            let (file, model) = model(steps)

            return withExtendedLifetime(file) {
                steps.indices.map { LDrawStepTurn.isStepTurned(at: UInt($0), in: model) }
            }
        }

        // MARK: - The rule

        @Test("A step is turned when its view is about 60 degrees or more from the step before", arguments: [
            ("0 45 0 REL", false), ("0 59 0 REL", false), ("0 60 0 REL", true), ("0 -90 0 REL", true),
            ("0 180 0 REL", true),
        ])
        func leastTurn(rotation: String, isTurned: Bool) {
            #expect(turns([Step(), Step(rotation: rotation)]) == [false, isTurned])
        }

        @Test("A model turned upside down is turned, and turned again when it is put back",
              arguments: ["180 0 0 REL", "0 0 180 REL"])
        func turnedOver(rotation: String) {
            #expect(turns([Step(), Step(rotation: rotation), Step(), Step(rotation: "END")])
                    == [false, true, false, true])
        }

        @Test("From above to below counts from about 30 degrees", arguments: [
            (23, -23, true), (15, -15, true), (10, -10, false), (-23, 23, true), (60, 5, false), (-23, -60, false),
            (-60, -5, true),
        ])
        func aboveToBelow(before: Int, after: Int, isTurned: Bool) {
            LDrawStepPartList.setEnabled(true)
            LDrawStepPartList.setUsesLPubScale(true)
            #expect(turns([Step(lines: ["ASSEM CAMERA_ANGLES GLOBAL \(before) 45"]),
                           Step(lines: ["ASSEM CAMERA_ANGLES GLOBAL \(after) 45"])]) == [false, isTurned])
        }

        @Test("Only a change counts: a turn that lasts is marked once, and its end again")
        func turnThatLasts() {
            #expect(turns([Step(), Step(rotation: "0 180 0 REL"), Step(), Step(rotation: "END"), Step()])
                    == [false, true, false, true, false])
            #expect(turns([Step(), Step(rotation: "0 50 0 ADD"), Step(rotation: "0 50 0 ADD")])
                    == [false, false, false])
        }

        @Test("The first printed step is not turned, and a step with no parts is passed over")
        func printedSteps() {
            #expect(turns([Step(rotation: "0 180 0 REL"), Step()]) == [false, false])
            #expect(turns([Step(lines: ["PAGE SIZE 8.5 11"], hasPart: false), Step(rotation: "0 180 0 REL")])
                    == [false, false])
            #expect(turns([Step(), Step(rotation: "0 180 0 REL", hasPart: false), Step()])[2])
        }

        @Test("A camera line turns the view as a ROTSTEP does")
        func cameraLine() {
            LDrawStepPartList.setEnabled(true)
            LDrawStepPartList.setUsesLPubScale(true)
            #expect(turns([Step(lines: ["ASSEM CAMERA_ANGLES GLOBAL 23 45"]),
                           Step(lines: ["ASSEM CAMERA_ANGLES LOCAL 23 -135"]), Step()])
                    == [false, true, true])
        }

        @Test("LPub3D's own line marks a step at any turn, but not the first step")
        func markedStep() {
            let line = "INSERT ROTATE_ICON"

            #expect(turns([Step(lines: [line]), Step(lines: [line])]) == [false, true])
        }

        @Test("A model with no steps to compare is not turned")
        func noSteps() {
            #expect(LDrawStepTurn.isStepTurned(at: 0, in: nil) == false)
            #expect(LDrawStepTurn.isStepTurned(at: 7, in: LDrawModel()) == false)
        }

        // MARK: - The sign's place

        private func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Box2 {
            Box2(origin: Point2(x: x, y: y), size: Size2(width: width, height: height))
        }

        private func points(_ corners: [(Double, Double)]) -> Data {
            corners.map { Point2(x: $0.0, y: $0.1) }.withUnsafeBufferPointer { Data(buffer: $0) }
        }

        private func corners(_ box: Box2) -> Data {
            points([(box.origin.x, box.origin.y), (box.origin.x + box.size.width, box.origin.y),
                    (box.origin.x + box.size.width, box.origin.y + box.size.height),
                    (box.origin.x, box.origin.y + box.size.height)])
        }

        private func overlaps(_ a: Box2, _ b: Box2, by room: Double = 0) -> Bool {
            a.origin.x - room < b.origin.x + b.size.width && b.origin.x - room < a.origin.x + a.size.width
                && a.origin.y - room < b.origin.y + b.size.height && b.origin.y - room < a.origin.y + a.size.height
        }

        private func isInside(_ inner: Box2, _ outer: Box2) -> Bool {
            inner.origin.x >= outer.origin.x - 0.01 && inner.origin.y >= outer.origin.y - 0.01
                && inner.origin.x + inner.size.width <= outer.origin.x + outer.size.width + 0.01
                && inner.origin.y + inner.size.height <= outer.origin.y + outer.size.height + 0.01
        }

        /// An assembly drawn as a diamond, which leaves the corners of its box free.
        private let assembly = (box: Box2(origin: Point2(x: 300, y: 200), size: Size2(width: 400, height: 300)),
                                outline: [(500.0, 200.0), (700.0, 350.0), (500.0, 500.0), (300.0, 350.0)])

        private func sign(clearOf obstacles: [Box2] = [], room: Box2? = nil) -> Box2 {
            LDrawStepTurn.signRect(side: 40, leastSide: 24, besideAssembly: assembly.box,
                                   outline: points(assembly.outline), obstacles: obstacles.map(corners),
                                   inRoom: room ?? box(0, 0, 1000, 800), gap: 6)
        }

        @Test("The sign goes in the free lower right corner of the assembly's box, close to the assembly")
        func signInTheCorner() {
            let sign = sign()

            #expect(sign.size.width == 40)
            #expect(sign.size.height == 40)
            #expect(isInside(sign, assembly.box))
            #expect(sign.origin.x > 500)
            #expect(sign.origin.y > 350)
            // The sign's nearest corner against the edge from (700, 350) to (500, 500).
            let distance = ((sign.origin.x - 700) * 150 + (sign.origin.y - 350) * 200) / 250
            #expect(distance >= 5)
            #expect(distance < 20)
        }

        @Test("With something in that corner the sign goes to another one, and never over what is there")
        func signInAnotherCorner() {
            let lowerRight = box(560, 380, 300, 300)
            let lowerLeft = box(100, 380, 350, 300)
            let left = sign(clearOf: [lowerRight])

            #expect(left.origin.x < 460)
            #expect(left.origin.y > 350)
            #expect(overlaps(left, lowerRight, by: 5) == false)

            let upper = sign(clearOf: [lowerRight, lowerLeft])

            #expect(upper.origin.y < 350)
            #expect(overlaps(upper, lowerRight, by: 5) == false)
            #expect(overlaps(upper, lowerLeft, by: 5) == false)
        }

        @Test("The sign stays in its room, and covers the assembly before it covers an obstacle")
        func signWithNoFreePlace() {
            let room = box(420, 280, 160, 140)
            let list = box(420, 280, 160, 80)
            let sign = sign(clearOf: [list], room: room)

            #expect(sign.size.width == 24)
            #expect(isInside(sign, room))
            #expect(overlaps(sign, list) == false)

            // A room smaller than the sign still gets it in its middle.
            let small = self.sign(room: box(500, 300, 20, 20))
            #expect(small.size.width == 24)
            #expect(abs(small.origin.x + 12 - 510) < 0.01)
            #expect(abs(small.origin.y + 12 - 310) < 0.01)
        }

        @Test("Where a sign of its full size has no free place, it is only as much smaller as it has to be")
        func smallerSign() {
            func beside(_ width: Double) -> Box2 {
                LDrawStepTurn.signRect(side: 40, leastSide: 24, besideAssembly: box(100, 100, 200, 100), outline: nil,
                                       obstacles: [], inRoom: box(100, 100, 200 + width, 100), gap: 6)
            }

            #expect(beside(50).size.width == 40)
            #expect(beside(40).size.width < 36)
            #expect(beside(40).size.width > 30)
            #expect(overlaps(beside(40), box(100, 100, 200, 100)) == false)
            #expect(beside(28).size.width == 24)
            #expect(overlaps(beside(28), box(100, 100, 200, 100)) == false)
            #expect(beside(10).size.width == 24)
        }

        @Test("An assembly with no outline is as big as its box, so the sign goes beside the box")
        func signWithNoOutline() {
            let sign = LDrawStepTurn.signRect(side: 40, leastSide: 24, besideAssembly: assembly.box, outline: nil,
                                              obstacles: [], inRoom: box(0, 0, 1000, 800), gap: 6)

            #expect(overlaps(sign, assembly.box, by: 5) == false)
            #expect(overlaps(sign, assembly.box, by: 12))
        }

        // MARK: - The page

        private func page(_ steps: [Step], showing index: UInt) -> LDrawStepPartListPresentation {
            LDrawStepPartList.setEnabled(true)
            LDrawStepPartList.setUsesLPubScale(true)

            var steps = steps
            steps[0].lines = ["PAGE SIZE 8.5 11", "RESOLUTION 100 DPI"] + steps[0].lines

            let (file, model) = model(steps)
            model.setMaximumStepIndexForStepDisplay(index)

            var host = LDrawStepPartListHostState()
            host.viewSize = Size2(width: 1000, height: 800)
            host.assemblyScale = 1
            host.pageCenterInView = Point2(x: 500, y: 400)

            return withExtendedLifetime(file) { LDrawStepPartListPresentation(model: model, host: host) }
        }

        private let turned = [Step(), Step(rotation: "0 180 0 REL"), Step()]

        @Test("The sign is put beside the assembly, clear of the list and the number, and moves neither")
        func signOnAPage() {
            LDrawStepPartList.setShowsStepNumbers(true)

            let plain = page(turned, showing: 1)
            #expect(plain.hasTurnSign == false)

            LDrawStepPartList.setShowsTurnSigns(true)
            let page = page(turned, showing: 1)
            let assembly = box(420, 340, 160, 120)

            #expect(page.hasTurnSign)
            #expect(page.turnSignRect.size.width == 0)

            page.placeTurnSign(besideAssembly: assembly, outline: nil, arrows: [], inRoom: Box2())
            let sign = page.turnSignRect

            #expect(abs(sign.size.width - page.pointsPerPageInch / 2) < 0.01)
            #expect(sign.size.width == sign.size.height)
            #expect(isInside(sign, page.pageRect))
            #expect(overlaps(sign, assembly) == false)
            #expect(overlaps(sign, page.frameRect) == false)
            #expect(overlaps(sign, page.stepNumberRect) == false)
            #expect(page.frameRect.size.width > 0)
            #expect(page.frameRect.origin.x == plain.frameRect.origin.x)
            #expect(page.frameRect.origin.y == plain.frameRect.origin.y)

            page.placeTurnSign(at: Point2(x: 123, y: 45), side: 30)
            #expect(page.turnSignRect.size.width == 30)
            #expect(abs(page.turnSignRect.origin.x + 15 - 123) < 0.01)
            #expect(abs(page.turnSignRect.origin.y + 15 - 45) < 0.01)
        }

        @Test("The sign keeps off an arrow of a callout")
        func signClearOfAnArrow() throws {
            LDrawStepPartList.setShowsTurnSigns(true)

            let page = page(turned, showing: 1)
            let assembly = box(420, 340, 160, 120)

            page.placeTurnSign(besideAssembly: assembly, outline: nil, arrows: [], inRoom: Box2())
            let first = page.turnSignRect
            let middle = Point2(x: first.origin.x + first.size.width / 2, y: first.origin.y + first.size.height / 2)
            let arrows = [LDrawStepCalloutArrow(start: Point2(x: middle.x, y: middle.y + 200), tip: middle)]

            page.placeTurnSign(besideAssembly: assembly, outline: nil,
                               arrows: [arrows.withUnsafeBufferPointer { Data(buffer: $0) }], inRoom: Box2())
            let second = page.turnSignRect

            #expect(overlaps(second, box(middle.x, middle.y, 0, 200)) == false)
        }

        @Test("A step seen as the one before has no sign, and is given none")
        func noSign() {
            LDrawStepPartList.setShowsTurnSigns(true)

            let after = page(turned, showing: 2)

            after.placeTurnSign(besideAssembly: box(420, 340, 160, 120), outline: nil, arrows: [], inRoom: Box2())
            after.placeTurnSign(at: Point2(x: 123, y: 45), side: 30)
            #expect(after.hasTurnSign == false)
            #expect(after.turnSignRect.size.width == 0)
        }

        // MARK: - Several steps on a page

        /// The second and the third of four steps on one page, in one column or
        /// in two. The third is turned.
        private func groupPage(columns: Int, pageWidth: Double,
                               pageHeight: Double) throws -> LDrawStepGroupPresentation {
            LDrawStepPartList.setEnabled(true)
            LDrawStepPartList.setUsesLPubScale(true)

            let (file, model) = model([
                Step(lines: ["PAGE SIZE \(pageWidth) \(pageHeight)", "RESOLUTION 100 DPI"]),
                Step(lines: ["MULTI_STEP BEGIN"]),
                Step(rotation: "180 0 0 REL", lines: (columns > 1) ? ["MULTI_STEP DIVIDER"] : []),
                Step(lines: ["MULTI_STEP END"]),
            ])
            var host = LDrawStepGroupHostState()
            host.viewSize = Size2(width: 1000, height: 800)
            host.pointsPerPageInch = 72
            host.pageCenterInView = Point2(x: 500, y: 400)

            let group = try #require(LDrawStepGroup.groups(of: model).first)

            return try withExtendedLifetime(file) {
                try #require(LDrawStepGroupPresentation(group: group, host: host, pageNumbers: nil))
            }
        }

        @Test("On a page of several steps only the turned one has a sign, in its own room, and nothing moves for it",
              arguments: [1, 2], [true, false])
        func signInAGroup(columns: Int, showsNumbers: Bool) throws {
            LDrawStepPartList.setShowsStepNumbers(showsNumbers)

            for (width, height) in [(8.5, 11.0), (3.0, 11.0), (8.5, 3.0), (3.0, 2.0)] {
                LDrawStepPartList.setShowsTurnSigns(false)
                let plain = try groupPage(columns: columns, pageWidth: width, pageHeight: height)

                LDrawStepPartList.setShowsTurnSigns(true)
                let page = try groupPage(columns: columns, pageWidth: width, pageHeight: height)
                let cells = page.cells
                let sign = cells[1].presentation.turnSignRect

                #expect(plain.cells.map(\.presentation.hasTurnSign) == [false, false])
                #expect(cells.map(\.presentation.hasTurnSign) == [false, true])
                #expect(cells[0].presentation.turnSignRect.size.width == 0)
                #expect(sign.size.width <= 36)
                #expect(sign.size.width >= 21.5)
                #expect(isInside(sign, page.pageRect))
                #expect(overlaps(sign, cells[0].rect) == false)
                #expect(overlaps(sign, cells[1].presentation.frameRect) == false)
                #expect(overlaps(sign, cells[1].presentation.stepNumberRect) == false)
                #expect(page.fitsPage == plain.fitsPage)
                for (cell, before) in zip(cells, plain.cells) {
                    #expect(cell.rect.origin.x == before.rect.origin.x)
                    #expect(cell.rect.origin.y == before.rect.origin.y)
                    #expect(cell.presentation.frameRect.origin.x == before.presentation.frameRect.origin.x)
                    #expect(cell.presentation.frameRect.origin.y == before.presentation.frameRect.origin.y)
                }
            }
        }
    }
}
