//
//  LDrawStepBookletPageTests.swift
//  LDrawStepRenderingTests
//
//  Where a booklet's pages put their pictures, parts and text.
//
//  Created by Sergey Slobodenyuk on 2026-12-19.
//

import Testing
import Foundation
import CoreGraphics
import LDrawStepRendering

private let a4 = CGSize(width: 595, height: 842)
private let a4OnItsSide = CGSize(width: 842, height: 595)
private let margin: CGFloat = 36

fileprivate extension Canvas {

    /// Red, green, blue and alpha of the pixel at this column and row.
    func color(_ x: Int, _ y: Int) -> [UInt8] {
        let pixels = context.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let at = (y * width + x) * 4

        return [pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]]
    }

    /// Whether any pixel of the rect was drawn on.
    func isInked(in rect: CGRect) -> Bool {
        for y in max(Int(rect.minY), 0)..<min(Int(rect.maxY), height) {
            for x in max(Int(rect.minX), 0)..<min(Int(rect.maxX), width) where isInked(x, y) {
                return true
            }
        }
        return false
    }
}

/// A picture of one color.
private func picture(red: CGFloat, green: CGFloat, blue: CGFloat) -> CGImage {
    let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

    context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    return context.makeImage()!
}

private func parts(_ count: Int, pictured: Bool = true) -> [LDrawStepBookletPart] {
    (0..<count).map { index in
        LDrawStepBookletPart(picture: pictured ? picture(red: 0, green: 0, blue: 1) : nil,
                             count: "\(index + 1)×", name: "3001")
    }
}

private func step(_ number: String, parts count: Int) -> LDrawStepBookletStep {
    let step = LDrawStepBookletStep()

    step.number = number
    step.parts = parts(count)
    return step
}

@Suite("A booklet's page of steps")
struct LDrawStepBookletPageTests {

    @Test("On upright paper one step's picture is under the band for its parts and number")
    func onePictureRect() {
        let rect = LDrawStepBookletPage.pictureRect(ofStepAt: 0, stepsOnAPage: 1, paperSize: a4)
        let page = LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 1)

        page.steps = [step("76", parts: 3)]

        #expect(rect.minX == margin)
        #expect(rect.maxX == a4.width - margin)
        #expect(rect.maxY == a4.height - margin)
        #expect(rect.minY > page.partsRect(ofStepAt: 0).maxY)
        #expect(rect.height > a4.height / 2)
    }

    @Test("On paper lying on its side the picture takes all the room inside the margins")
    func onePictureRectOnItsSide() {
        let rect = LDrawStepBookletPage.pictureRect(ofStepAt: 0, stepsOnAPage: 1, paperSize: a4OnItsSide)
        let page = LDrawStepBookletPage(paperSize: a4OnItsSide, stepsOnAPage: 1)

        page.steps = [step("76", parts: 3)]

        #expect(rect == CGRect(x: margin, y: margin, width: a4OnItsSide.width - 2 * margin,
                               height: a4OnItsSide.height - 2 * margin))
        #expect(page.partsRect(ofStepAt: 0).origin == rect.origin)
    }

    @Test("Four steps have four pictures of one size that do not meet")
    func fourPictureRects() {
        let rects = (0..<UInt(4)).map {
            LDrawStepBookletPage.pictureRect(ofStepAt: $0, stepsOnAPage: 4, paperSize: a4)
        }

        for (index, rect) in rects.enumerated() {
            #expect(rect.size == rects[0].size)
            #expect(rect.minX >= margin && rect.maxX <= a4.width - margin)
            #expect(rect.minY > margin && rect.maxY <= a4.height - margin)
            for other in rects[(index + 1)...] {
                #expect(rect.intersects(other) == false)
            }
        }
        #expect(rects[1].minX > rects[0].maxX)
        #expect(rects[2].minY > rects[0].maxY)
    }

    @Test("A paper too small for the band has no picture")
    func noRoomNoPicture() {
        let rect = LDrawStepBookletPage.pictureRect(ofStepAt: 0, stepsOnAPage: 1,
                                                    paperSize: CGSize(width: 200, height: 100))

        #expect(rect.isEmpty)
    }

    @Test("The box grows with its parts, then starts another row")
    func theBoxGrows() {
        let page = LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 1)

        page.steps = [step("1", parts: 1)]
        let one = page.partsRect(ofStepAt: 0)

        page.steps = [step("1", parts: 3)]
        let three = page.partsRect(ofStepAt: 0)

        page.steps = [step("1", parts: 30)]
        let many = page.partsRect(ofStepAt: 0)

        #expect(one.origin == CGPoint(x: margin, y: margin))
        #expect(three.width > one.width)
        #expect(three.height == one.height)
        #expect(many.maxX <= a4.width - margin)
        #expect(many.height > 2 * one.height)
    }

    @Test("A step with no parts has no box")
    func noPartsNoBox() {
        let page = LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 1)

        page.steps = [step("1", parts: 0)]

        #expect(page.partsRect(ofStepAt: 0).isEmpty)
        #expect(page.partsRect(ofStepAt: 5).isEmpty)
    }

    @Test("On a page of four a box ends at its step's right edge, above its picture")
    func fourBoxes() {
        let page = LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 4)

        page.steps = (1...4).map { step("\($0)", parts: 2) }

        for index in 0..<UInt(4) {
            let box = page.partsRect(ofStepAt: index)
            let picture = LDrawStepBookletPage.pictureRect(ofStepAt: index, stepsOnAPage: 4, paperSize: a4)

            let number = page.numberRect(ofStepAt: index)

            #expect(abs(box.maxX - picture.maxX) < 0.01)
            #expect(box.maxY < picture.minY)
            #expect(box.minX > picture.minX + 10)
            #expect(number.minX == picture.minX && number.maxX < box.minX && number.maxY < picture.minY)
        }
    }

    @Test("Any other count of steps on a page is taken as one or four")
    func capacityIsOneOrFour() {
        #expect(LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 0).capacity == 1)
        #expect(LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 2).capacity == 4)
        #expect(LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 9).capacity == 4)
    }

    @Test("A page draws its picture, its box, its number and the page's number where it says")
    func drawsOneStep() {
        let page = LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 1)
        let one = step("76", parts: 2)
        let canvas = Canvas(width: Int(a4.width), height: Int(a4.height))

        one.picture = picture(red: 1, green: 0, blue: 0)
        page.steps = [one]
        page.modelName = "seat"
        page.buildNote = "build 2"
        page.pageNumber = "217"
        page.draw(in: canvas.context)

        let rect = LDrawStepBookletPage.pictureRect(ofStepAt: 0, stepsOnAPage: 1, paperSize: a4)
        let box = page.partsRect(ofStepAt: 0)

        // The picture fills its rectangle and nothing round it.
        #expect(canvas.color(Int(rect.midX), Int(rect.midY)) == [255, 0, 0, 255])
        #expect(canvas.isInked(Int(rect.midX), Int(rect.minY) - 2) == false)
        // The first part's picture is in the box.
        #expect(canvas.color(Int(box.minX) + 30, Int(box.minY) + 30) == [0, 0, 255, 255])
        // The number is under the box, the names at the top right, the page's number at the bottom right.
        let number = page.numberRect(ofStepAt: 0)

        #expect(number.minX == margin && number.minY > box.maxY && number.maxY < rect.minY)
        #expect(canvas.isInked(in: number))
        #expect(canvas.isInked(in: CGRect(x: a4.width - margin - 50, y: margin, width: 50, height: 28)))
        #expect(canvas.isInked(in: CGRect(x: a4.width - margin - 30, y: a4.height - margin, width: 30, height: 24)))
        #expect(canvas.isInked(in: CGRect(x: margin, y: a4.height - margin, width: 200, height: 24)) == false)
    }

    @Test("A part with no picture has its name in its place")
    func aPartWithoutPicture() {
        let page = LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 1)
        let one = LDrawStepBookletStep()
        let canvas = Canvas(width: Int(a4.width), height: Int(a4.height))

        one.number = "1"
        one.parts = parts(1, pictured: false)
        page.steps = [one]
        page.draw(in: canvas.context)

        let box = page.partsRect(ofStepAt: 0)
        let cell = CGRect(x: box.minX + 8, y: box.minY + 8, width: 44, height: 44)
        var dark = 0

        for y in Int(cell.minY)..<Int(cell.maxY) {
            for x in Int(cell.minX)..<Int(cell.maxX) where canvas.color(x, y)[0] < 160 {
                dark += 1
            }
        }
        #expect(dark > 10)
    }

    @Test("A page of four draws each step's picture in its own place")
    func drawsFourSteps() {
        let page = LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 4)
        let canvas = Canvas(width: Int(a4.width), height: Int(a4.height))
        let steps = (1...3).map { step("\($0)", parts: 1) }

        for one in steps {
            one.picture = picture(red: 0, green: 1, blue: 0)
        }
        page.steps = steps
        page.draw(in: canvas.context)

        for index in 0..<UInt(4) {
            let rect = LDrawStepBookletPage.pictureRect(ofStepAt: index, stepsOnAPage: 4, paperSize: a4)
            let drawn = canvas.color(Int(rect.midX), Int(rect.midY)) == [0, 255, 0, 255]

            #expect(drawn == (index < 3))
        }
    }

    @Test("A step that keeps its picture clear has it under its parts and number, in both kinds of room",
          arguments: [1, 4])
    func keepsThePictureClear(capacity: Int) {
        let page = LDrawStepBookletPage(paperSize: a4OnItsSide, stepsOnAPage: UInt(capacity))
        let one = step("12", parts: 3)

        page.steps = [one]

        let room = page.pictureRect(ofStepAt: 0)

        #expect(room == LDrawStepBookletPage.pictureRect(ofStepAt: 0, stepsOnAPage: UInt(capacity),
                                                         paperSize: a4OnItsSide))
        #expect(room.intersects(page.partsRect(ofStepAt: 0)))

        one.keepsPictureClear = true

        let clear = page.pictureRect(ofStepAt: 0)

        #expect(clear.minY > page.partsRect(ofStepAt: 0).maxY)
        #expect(clear.minY > page.numberRect(ofStepAt: 0).maxY)
        #expect(clear.minX == room.minX && clear.maxX == room.maxX && clear.maxY == room.maxY)
    }

    @Test("A picture of another shape than its room is fitted inside it, centered")
    func fitsAPictureOfAnotherShape() {
        let page = LDrawStepBookletPage(paperSize: a4OnItsSide, stepsOnAPage: 1)
        let canvas = Canvas(width: Int(a4OnItsSide.width), height: Int(a4OnItsSide.height))
        let one = step("3", parts: 2)

        // The picture is square, and the room under the parts is much wider.
        one.picture = picture(red: 0, green: 1, blue: 0)
        one.keepsPictureClear = true
        page.steps = [one]
        page.draw(in: canvas.context)

        let clear = page.pictureRect(ofStepAt: 0)
        let green: [UInt8] = [0, 255, 0, 255]
        let half = Int(clear.height / 2)

        #expect(canvas.color(Int(clear.midX), Int(clear.midY)) == green)
        #expect(canvas.color(Int(clear.midX), Int(clear.minY) + 2) == green)
        #expect(canvas.color(Int(clear.midX), Int(clear.maxY) - 2) == green)
        #expect(canvas.color(Int(clear.midX) - half + 2, Int(clear.midY)) == green)
        #expect(canvas.color(Int(clear.midX) + half - 2, Int(clear.midY)) == green)
        #expect(canvas.isInked(Int(clear.midX) - half - 3, Int(clear.midY)) == false)
        #expect(canvas.isInked(Int(clear.midX) + half + 3, Int(clear.midY)) == false)
        #expect(canvas.isInked(Int(clear.midX), Int(clear.minY) - 3) == false)
    }

    @Test("In a PDF the text stays text")
    func textStaysText() throws {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: a4)
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        let pdf = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        let page = LDrawStepBookletPage(paperSize: a4, stepsOnAPage: 1)

        page.steps = [step("76", parts: 1)]
        page.pageNumber = "217"
        pdf.beginPDFPage(nil)
        pdf.translateBy(x: 0, y: a4.height)
        pdf.scaleBy(x: 1, y: -1)
        page.draw(in: pdf)
        pdf.endPDFPage()
        pdf.closePDF()

        let document = try #require(CGPDFDocument(CGDataProvider(data: data as CFData)!))
        let text = String(decoding: data as Data, as: UTF8.self)

        #expect(document.numberOfPages == 1)
        #expect(text.contains("/Font"))
    }
}

@Suite("A booklet's page of parts and its cover")
struct LDrawStepBookletOtherPagesTests {

    @Test("A page holds whole rows of parts inside the margins")
    func partsOnAPage() {
        #expect(LDrawStepBookletPartsPage.partsOnAPage(ofSize: a4) == 48)
        #expect(LDrawStepBookletPartsPage.partsOnAPage(ofSize: a4OnItsSide) == 45)
        #expect(LDrawStepBookletPartsPage.partsOnAPage(ofSize: CGSize(width: 60, height: 60)) == 0)
    }

    @Test("Parts past what a page holds are left out, and nothing is drawn in the margins but the foot")
    func drawsParts() {
        let page = LDrawStepBookletPartsPage(paperSize: a4)
        let canvas = Canvas(width: Int(a4.width), height: Int(a4.height))

        page.title = "Parts"
        page.parts = parts(60)
        page.pageNumber = "301"
        page.footnote = "A note"
        page.draw(in: canvas.context)

        let ink = canvas.inkBounds!

        #expect(ink.origin.x >= Double(margin) - 1)
        #expect(ink.origin.x + ink.size.width <= Double(a4.width - margin) + 1)
        #expect(ink.origin.y >= Double(margin) - 1)
        // The first part's picture, under the heading.
        #expect(canvas.color(Int(margin) + 20, Int(margin) + 34 + 20) == [0, 0, 255, 255])
        // The foot: the note on the left, the page's number on the right.
        #expect(canvas.isInked(in: CGRect(x: margin, y: a4.height - margin, width: 60, height: 24)))
        #expect(canvas.isInked(in: CGRect(x: a4.width - margin - 30, y: a4.height - margin, width: 30, height: 24)))
    }

    @Test("The cover has its picture under its title")
    func drawsTheCover() {
        let cover = LDrawStepBookletCover(paperSize: a4)
        let canvas = Canvas(width: Int(a4.width), height: Int(a4.height))
        let rect = LDrawStepBookletCover.pictureRect(forPaperSize: a4)

        cover.title = "Caterham 7"
        cover.subtitle = "930 parts"
        cover.picture = picture(red: 1, green: 0, blue: 0)
        cover.draw(in: canvas.context)

        #expect(rect.minX == margin && rect.maxX == a4.width - margin)
        #expect(rect.maxY < a4.height - margin)
        #expect(canvas.color(Int(rect.midX), Int(rect.midY)) == [255, 0, 0, 255])
        #expect(canvas.isInked(in: CGRect(x: a4.width / 2 - 60, y: 0, width: 120, height: rect.minY)))
        #expect(canvas.isInked(in: CGRect(x: 0, y: 0, width: 150, height: rect.minY)) == false)
    }
}
