//
//  LDrawStandInTests.swift
//  UnitTests
//
//  Tests for the shape drawn in the place of a missing part.
//
//  Created by Sergey Slobodenyuk on 2027-01-02.
//

import Testing
import Foundation
import LDrawCore

/// A cube with sides of 20 about the origin.
private func cube() -> LDrawStandIn {
    let corners = (0..<8).map { index in
        Point3(x: index & 1 == 0 ? -10 : 10, y: index & 2 == 0 ? -10 : 10, z: index & 4 == 0 ? -10 : 10)
    }
    let faces: [[NSNumber]] = [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]

    return LDrawStandIn(corners: corners, faces: faces)
}

private func directives<Kind: LDrawDirective>(_ kind: Kind.Type, in model: LDrawModel) -> [Kind] {
    (model.steps() as? [LDrawStep] ?? []).flatMap { $0.subdirectives() as? [LDrawDirective] ?? [] }
        .compactMap { $0 as? Kind }
}

@Suite("The stand-in of a missing part")
struct LDrawStandInTests {

    @Test("Each edge is drawn once, and dashed from corner to corner")
    func edges() {
        let shape = cube()

        #expect(directives(LDrawTriangle.self, in: shape.solid).count == 12)
        #expect(directives(LDrawLine.self, in: shape.solid).count == 12)

        let dashes = directives(LDrawLine.self, in: shape.outline)
        var ends = Set<[Double]>()
        for dash in dashes {
            for end in [dash.vertex1(), dash.vertex2()] {
                let corner = [Double(end.x), Double(end.y), Double(end.z)]
                if corner.allSatisfy({ abs($0) == 10 }) {
                    ends.insert(corner)
                }
            }
        }

        // 20 long, in dashes and gaps of 3 each.
        #expect(dashes.count == 12 * 4)
        #expect(ends.count == 8)
    }

    /// Lists leave room by the extent, so nothing drawn may reach past it.
    @Test("The extent goes round all that is drawn, and hardly further")
    func extent() {
        let shape = cube()
        let extent = shape.extent.boundingBox3()
        let drawn = shape.outline.boundingBox3()

        #expect(extent.min.x <= drawn.min.x && extent.min.y <= drawn.min.y && extent.min.z <= drawn.min.z)
        #expect(extent.max.x >= drawn.max.x && extent.max.y >= drawn.max.y && extent.max.z >= drawn.max.z)
        #expect(extent.max.x < 11)
    }
}
