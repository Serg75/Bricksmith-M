//
//  LDrawPlacedColorTests.swift
//  UnitTests
//
//  A file draws its active model in the color the model is placed in, and
//  leaves the main color as it is when the model has none.
//

import Testing
import Foundation
import LDrawCore

/// Writes down the colors pushed and popped.
private final class ColorRenderer: NSObject, LDrawCoreRenderer {

    var events: [String] = []

    func pushColor(_ color: UnsafeMutablePointer<Float>?) {
        let rgba = (0 ..< 4).map { String(format: "%.1f", color?[$0] ?? -1) }
        events.append("color " + rgba.joined(separator: " "))
    }
    func popColor() { events.append("end") }

    func push(_ highlight: LDrawRenderHighlight, alert: Bool) {}
    func popHighlight() {}
    func pushMatrix(_ matrix: UnsafeMutablePointer<Float>) {}
    func popMatrix() {}
    func checkCull(_ minXYZ: UnsafeMutablePointer<Float>, to maxXYZ: UnsafeMutablePointer<Float>) -> Int32 { 0 }
    func drawBox(from minXyz: UnsafeMutablePointer<Float>, to maxXyz: UnsafeMutablePointer<Float>) {}
    func pushWireFrame() {}
    func popWireFrame() {}
    func pushAlphaModulation(_ factor: Float) {}
    func pushSeeThrough(_ factor: Float) {}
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

/// A model that writes down that it was drawn.
private final class RecordedModel: LDrawMPDModel {

    override func drawSelf(_ renderer: any LDrawCoreRenderer) {
        (renderer as? ColorRenderer)?.events.append("model")
    }
}

@Suite("The color a model is placed in")
struct LDrawPlacedColorTests {

    private func color(_ code: Int32, _ rgba: [Float] = [1, 1, 0, 1]) -> LDrawColor {
        var rgba = rgba
        let color = LDrawColor()
        color.setColorCode(LDrawColorT(rawValue: code)!)
        color.setColorRGBA(&rgba)
        return color
    }

    private func eventsDrawing(placedIn color: LDrawColor?) -> [String] {
        let file = LDrawFile()
        let model = RecordedModel()
        let renderer = ColorRenderer()

        file.addSubmodel(model)
        file.setActiveModel(model)
        model.setPlacedColor(color)
        file.drawSelf(renderer)
        return renderer.events
    }

    @Test("The active model is drawn in its placed color")
    func drawnInThePlacedColor() {
        #expect(eventsDrawing(placedIn: color(14)) == ["color 1.0 1.0 0.0 1.0", "model", "end"])
    }

    @Test("With no placed color, none is given to the renderer")
    func drawnAsItIs() {
        #expect(eventsDrawing(placedIn: nil) == ["model"])
    }

    @Test("The main color counts as no placed color")
    func mainColorIsNone() {
        let model = LDrawModel()

        model.setPlacedColor(color(14))
        #expect(model.placedColor()?.colorCode().rawValue == 14)

        model.setPlacedColor(color(16))
        #expect(model.placedColor() == nil)
    }
}
