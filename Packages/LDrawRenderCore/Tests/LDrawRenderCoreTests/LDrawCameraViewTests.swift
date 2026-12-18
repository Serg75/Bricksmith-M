//
//  LDrawCameraViewTests.swift
//  LDrawRenderCoreTests
//
//  Tests for a camera taking the view of another.
//

import Testing
import Foundation
import LDrawCore
import LDrawRenderCore

@Suite("Taking another camera's view")
struct LDrawCameraViewTests {

    /// Cameras need a scroller to work out their matrices.
    final class Scroller: NSObject, LDrawCameraScroller {
        func reflectLogicalDocumentRect(_ newDocumentRect: Box2, visibleRect: Box2) {}
        func reflectScaleFactor(_ newScaleFactor: CGFloat) {}
    }

    private let scroller = Scroller()

    /// A camera on a 1000 × 800 surface, turned, zoomed and scrolled off the middle.
    private func viewCamera(_ mode: LDrawProjectionMode) -> LDrawCamera {
        let camera = LDrawCamera()
        camera.setScroller(scroller)
        camera.graphicsSurfaceSize = Size2(width: 1000, height: 800)
        camera.setModelSize(Box3(min: Point3(x: -120, y: -80, z: -60), max: Point3(x: 140, y: 40, z: 90)))
        camera.setProjectionMode(mode)
        camera.setViewingAngle(Point3(x: 30, y: 45, z: 0))
        camera.setZoomPercentage(150)
        camera.scroll(by: Point2(x: 70, y: -45))
        return camera
    }

    /// Where a model point lands, from -1 to 1 across the surface each way.
    private func place(_ point: Point3, in camera: LDrawCamera) -> (x: Double, y: Double) {
        let m = camera.modelView()
        let p = camera.projection()
        var eye = [Float](repeating: 0, count: 4)
        let model: [Float] = [Float(point.x), Float(point.y), Float(point.z), 1]
        for row in 0..<4 {
            eye[row] = (0..<4).reduce(0) { $0 + m[$1 * 4 + row] * model[$1] }
        }
        var clip = [Float](repeating: 0, count: 4)
        for row in 0..<4 {
            clip[row] = (0..<4).reduce(0) { $0 + p[$1 * 4 + row] * eye[$1] }
        }
        return (Double(clip[0] / clip[3]), Double(clip[1] / clip[3]))
    }

    @Test("A smaller surface shows the middle of the other's view at the same scale",
          arguments: [LDrawProjectionMode.perspective, .orthographic])
    func smallerSurfaceShowsMiddle(mode: LDrawProjectionMode) {
        let view = viewCamera(mode)
        let picture = LDrawCamera()
        picture.setScroller(scroller)
        picture.graphicsSurfaceSize = Size2(width: 600, height: 300)
        picture.takeView(of: view)

        let points = [Point3(x: 0, y: 0, z: 0), Point3(x: 100, y: -50, z: 20), Point3(x: -80, y: 30, z: -40)]
        for point in points {
            let seen = place(point, in: view)
            let taken = place(point, in: picture)
            #expect(abs(taken.x - seen.x * 1000 / 600) < 1e-4)
            #expect(abs(taken.y - seen.y * 800 / 300) < 1e-4)
        }
        #expect(picture.zoomPercentage() == view.zoomPercentage())
        #expect(picture.projectionMode() == mode)
    }
}
