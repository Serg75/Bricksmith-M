//
//  RowMeshTests.swift
//  LDrawRenderCoreTests
//
//  Tests for copying a straight piece's mesh to between two ends.
//

import Testing
import Foundation
import LDrawCore
import LDrawRenderCore

@Suite("A row's mesh")
struct RowMeshTests {

    private typealias Point = SIMD3<Float>

    private static let stride = 10

    /// A vertex as a finished mesh has it, in one color.
    private func vertex(_ place: Point, _ normal: Point) -> [Float] {
        [place.x, place.y, place.z, normal.x, normal.y, normal.z, 0.2, 0.4, 0.6, 1]
    }

    /// Points round a piece 1 LDU long, at y = 0 and then at y = 1, with normals straight out.
    private func tube(sides: Int, radius: Float) -> [Float] {
        [Float(0), 1].flatMap { y in
            (0..<sides).flatMap { side -> [Float] in
                let angle = Float(side) * 2 * .pi / Float(sides)
                let out = Point(cos(angle), 0, sin(angle))
                return vertex(out * radius + Point(0, y, 0), out)
            }
        }
    }

    private func end(_ place: Point, x: Point, z: Point, joined: Bool = false) -> LDrawRowEnd {
        LDrawRowEnd(place: (place.x, place.y, place.z), x: (x.x, x.y, x.z), z: (z.x, z.y, z.z), joined: joined)
    }

    private func placed(_ vertices: [Float], _ ends: [LDrawRowEnd]) -> [(place: Point, normal: Point)] {
        var result = [Float](repeating: 0, count: vertices.count)
        LDrawRowMeshPlaceVertices(vertices, Int32(vertices.count / Self.stride), ends, &result)
        return Swift.stride(from: 0, to: result.count, by: Self.stride).map { at in
            (Point(result[at], result[at + 1], result[at + 2]), Point(result[at + 3], result[at + 4], result[at + 5]))
        }
    }

    private func dot(_ a: Point, _ b: Point) -> Float { (a * b).sum() }

    @Test("Only a mesh with every vertex at y = 0 or 1 fits")
    func fits() {
        var vertices = tube(sides: 8, radius: 6)
        #expect(LDrawRowMeshFits(vertices, 16))

        vertices += vertex(Point(6, 0.5, 0), Point(1, 0, 0))
        #expect(!LDrawRowMeshFits(vertices, 17))
        #expect(!LDrawRowMeshFits(vertices, 0))
    }

    @Test("Two pieces that share an end have the same places and normals there")
    func sharedEnd() {
        let sides = 12
        let piece = tube(sides: sides, radius: 5)
        let first = end(Point(0, 0, 0), x: Point(1, 0, 0), z: Point(0, 0, 1))
        let shared = end(Point(1, 9, 2), x: Point(0.96, 0, 0.28), z: Point(-0.28, 0, 0.96))
        let last = end(Point(4, 17, 3), x: Point(0.8, -0.6, 0), z: Point(0, 0, 1))
        let before = placed(piece, [first, shared])
        let after = placed(piece, [shared, last])

        for side in 0..<sides {
            #expect(before[sides + side].place == after[side].place)
            #expect(before[sides + side].normal == after[side].normal)
        }
    }

    @Test("A normal stays square to a stretched side")
    func stretched() {
        // Twice as wide along x, on an end that is turned a quarter about y.
        let ends = [end(Point(0, 0, 0), x: Point(0, 0, -2), z: Point(1, 0, 0)),
                    end(Point(0, 10, 0), x: Point(0, 0, -2), z: Point(1, 0, 0))]
        let half = Float(0.5).squareRoot()
        let result = placed(vertex(Point(3, 0, 3), Point(half, 0, half)), ends)

        #expect(result[0].place == Point(3, 0, -6))

        // The side runs from (6, 0) to (0, 6) in the piece, so from (0, -12) to (6, 0) here.
        #expect(abs(dot(result[0].normal, Point(6, 0, 12))) < 1e-5)
        #expect(result[0].normal.x > 0)
        #expect(abs(dot(result[0].normal, result[0].normal) - 1) < 1e-5)
    }

    @Test("The normal of a closed end points out of it, also in a mirrored piece", arguments: [Float(1), -1])
    func closedEnd(side: Float) {
        let ends = [end(Point(0, 0, 0), x: Point(side, 0, 0), z: Point(0, 0, 1)),
                    end(Point(0, 10, 0), x: Point(side, 0, 0), z: Point(0, 0, 1))]
        let result = placed(vertex(Point(1, 0, 0), Point(0, -1, 0)) + vertex(Point(1, 1, 0), Point(0, 1, 0)), ends)

        #expect(result[0].normal == Point(0, -1, 0))
        #expect(result[1].normal == Point(0, 1, 0))
    }

    @Test("What lies flat in a joined end is left out")
    func joinedEnd() {
        let vertices = tube(sides: 4, radius: 5)        // 0 to 3 at the start, 4 to 7 at the end
        let plain = Point(1, 0, 0), across = Point(0, 0, 1)
        let ends = [end(Point(0, 0, 0), x: plain, z: across), end(Point(0, 10, 0), x: plain, z: across, joined: true)]

        let copied = { (indices: [UInt32], corners: Int32) -> [UInt32] in
            var result = [UInt32](repeating: 0, count: indices.count)
            let count = LDrawRowMeshCopyIndices(vertices, indices, Int32(indices.count), corners, ends, 100, &result)
            return Array(result.prefix(Int(count)))
        }

        #expect(copied([0, 1, 2, 4, 5, 6, 0, 1, 5], 3) == [100, 101, 102, 100, 101, 105])
        #expect(copied([0, 1, 4, 5, 1, 5], 2) == [100, 101, 101, 105])

        // A conditional line's own two ends count, not its control points.
        #expect(copied([4, 5, 0, 1, 0, 4, 5, 7], 4) == [100, 104, 105, 107])
    }
}
