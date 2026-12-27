//
//  LDrawLSynthHighlightTests.swift
//  UnitTests
//
//  A hose or band draws all it has inside its own band, and a copy starts
//  without one.
//

import Testing
import Foundation
import LDrawCore

/// Writes down what is drawn, and the bands it is drawn in.
private final class RecordingRenderer: NSObject, LDrawCoreRenderer {

    var events: [String] = []

    func push(_ highlight: LDrawRenderHighlight, alert: Bool) {
        events.append("band \(highlight.rawValue)\(alert ? " alert" : "")")
    }
    func popHighlight() { events.append("end") }

    func pushMatrix(_ matrix: UnsafeMutablePointer<Float>) {}
    func popMatrix() {}
    func checkCull(_ minXYZ: UnsafeMutablePointer<Float>, to maxXYZ: UnsafeMutablePointer<Float>) -> Int32 { 0 }
    func drawBox(from minXyz: UnsafeMutablePointer<Float>, to maxXyz: UnsafeMutablePointer<Float>) {}
    func pushColor(_ color: UnsafeMutablePointer<Float>?) {}
    func popColor() {}
    func pushWireFrame() {}
    func popWireFrame() {}
    func pushAlphaModulation(_ factor: Float) {}
    func popAlphaModulation() {}
    func pushMark(_ mark: UnsafePointer<Float>) {}
    func popMark() {}
    func pushTexture(_ texSpec: UnsafeMutablePointer<LDrawTextureSpec>) {}
    func popTexture() {}
    func drawDragHandle(_ xyz: UnsafeMutablePointer<Float>, withSize size: Float) {}
    func beginDL() -> any LDrawCollector { fatalError("Nothing here makes a mesh") }
    func endDL(_ outHandle: UnsafeMutablePointer<LDrawMeshHandle?>,
               cleanupFunc: UnsafeMutablePointer<LDrawMeshCleanup_f?>) {}
    func drawDL(_ dl: LDrawMeshHandle?) {}
}

/// A part that writes down that it was drawn.
private final class RecordedPart: LDrawPart {

    var name = ""

    override func drawSelf(_ renderer: any LDrawCoreRenderer) {
        (renderer as? RecordingRenderer)?.events.append(name)
    }
}

private final class FixedBender: NSObject, LDrawLSynthBender {

    var pieces: [LDrawPart] = []

    func parts(for lsynth: LDrawLSynth) -> [LDrawPart]? { pieces }
}

// Inside the other suite, because the bender is process-wide and that suite
// runs its tests one at a time.
extension LDrawLSynthPartsTests {

    @Suite("The band around a hose")
    final class HighlightTests {

        deinit {
            LDrawLSynth.setBender(nil)
        }

        private func recordedPart(_ name: String) -> RecordedPart {
            let part = RecordedPart()
            part.name = name
            return part
        }

        /// A hose or band with one control part and one piece.
        private func hose(_ kind: LDrawLSynthClass) -> LDrawLSynth {
            let hose = LDrawLSynth()
            hose.setLsynthClass(kind)
            hose.insert(recordedPart("control"), at: 0)

            let bender = FixedBender()
            bender.pieces = [recordedPart("piece")]
            LDrawLSynth.setBender(bender)
            hose.synthesize()
            LDrawLSynth.setBender(nil)
            return hose
        }

        private func eventsDrawing(_ hose: LDrawLSynth) -> [String] {
            let renderer = RecordingRenderer()
            hose.drawSelf(renderer)
            return renderer.events
        }

        @Test("A hose has no band until it is given one")
        func noBandAtFirst() {
            #expect(hose(.hose).highlight == .none)
            #expect(eventsDrawing(hose(.hose)) == ["piece"])
        }

        @Test("The pieces are drawn inside the hose's band")
        func piecesAreInTheBand() {
            let hose = hose(.hose)
            hose.highlight = .secondary

            #expect(eventsDrawing(hose) == ["band 2", "piece", "end"])
        }

        @Test("The wheels of a band are inside its band too")
        func wheelsAreInTheBand() {
            let band = hose(.band)
            band.highlight = .secondary

            #expect(band.alwaysDrawsConstraints())
            #expect(eventsDrawing(band) == ["band 2", "control", "piece", "end"])
        }

        @Test("A hidden hose draws no band")
        func hiddenHosesDrawNoBand() {
            let hose = hose(.hose)
            hose.highlight = .secondary
            hose.setHidden(true)

            #expect(eventsDrawing(hose).isEmpty)
        }

        @Test("A copy starts without a band")
        func copiesHaveNoBand() throws {
            let hose = hose(.hose)
            hose.highlight = .secondary

            let copied = try #require(hose.copy() as? LDrawLSynth)

            #expect(copied.highlight == .none)
        }
    }
}
