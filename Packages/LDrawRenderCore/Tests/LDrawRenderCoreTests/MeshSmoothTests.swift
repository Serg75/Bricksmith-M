//
//  MeshSmoothTests.swift
//  LDrawRenderCoreTests
//
//  Tests for the normals and shared vertices of a smoothed mesh.
//

import Testing
import Foundation
import LDrawRenderCore

@Suite("Smoothing a mesh", .serialized)
struct MeshSmoothTests {

    private typealias Point = SIMD3<Float>

    /// One corner of a triangle in a finished mesh.
    private struct Corner {
        let place: Point
        let normal: Point
    }

    /// Smooths a mesh of triangles and lines, and gives its triangles' corners
    /// and how many vertices it ended up with.
    private func smooth(triangles: [[Point]], lines: [[Point]]) -> (corners: [Corner], vertexCount: Int) {
        MeshSmoothSetHasQuads(0)
        let mesh = create_mesh(Int32(triangles.count), 0, Int32(lines.count), 0)
        let color: [Float] = [1, 0, 0, 1]
        let numbers = { (point: Point) in [point.x, point.y, point.z] }

        for triangle in triangles {
            add_face(mesh, numbers(triangle[0]), numbers(triangle[1]), numbers(triangle[2]), nil, color, 0)
        }
        for line in lines {
            add_face(mesh, numbers(line[0]), numbers(line[1]), nil, nil, color, 0)
        }
        finish_faces_and_sort(mesh)
        add_creases(mesh)
        find_and_remove_t_junctions(mesh)
        finish_creases_and_join(mesh)
        smooth_vertices(mesh)
        merge_vertices(mesh)

        var vertexCount: Int32 = 0
        var indexCount: Int32 = 0
        get_final_mesh_counts(mesh, &vertexCount, &indexCount)

        var vertices = [Float](repeating: 0, count: Int(vertexCount) * 10)
        var indices = [UInt32](repeating: 0, count: Int(indexCount))
        var lineStart: [Int32] = [0], lineCount: [Int32] = [0]
        var conditionalStart: [Int32] = [0], conditionalCount: [Int32] = [0]
        var triangleStart: [Int32] = [0], triangleCount: [Int32] = [0]
        var quadStart: [Int32] = [0], quadCount: [Int32] = [0]

        write_indexed_mesh(mesh, vertexCount, &vertices, indexCount, &indices, 0,
                           &lineStart, &lineCount, &conditionalStart, &conditionalCount,
                           &triangleStart, &triangleCount, &quadStart, &quadCount)
        destroy_mesh(mesh)

        let used = indices[Int(triangleStart[0])..<Int(triangleStart[0] + triangleCount[0])]
        let corners = used.map { index -> Corner in
            let at = Int(index) * 10
            return Corner(place: Point(vertices[at], vertices[at + 1], vertices[at + 2]),
                          normal: Point(vertices[at + 3], vertices[at + 4], vertices[at + 5]))
        }
        return (corners, Int(vertexCount))
    }

    private func dot(_ a: Point, _ b: Point) -> Float { (a * b).sum() }

    /// An open tube along Y, each flat side cut into two triangles the same way.
    private func tube(sides: Int, radius: Float, length: Float) -> (triangles: [[Point]], lines: [[Point]]) {
        let rim = { (side: Int, y: Float) -> Point in
            let angle = Float(side % sides) * 2 * .pi / Float(sides)
            return Point(radius * cos(angle), y, radius * sin(angle))
        }
        var triangles: [[Point]] = []
        var lines: [[Point]] = []

        for side in 0..<sides {
            let (a, b) = (rim(side, 0), rim(side + 1, 0))
            let (c, d) = (rim(side + 1, length), rim(side, length))

            triangles += [[a, b, c], [c, d, a]]
            lines += [[a, b], [c, d]]
        }
        return (triangles, lines)
    }

    @Test("A tube's normals point straight out at both its ends", arguments: [Float(0.3), 1, 16])
    func tubeNormalsPointOut(length: Float) {
        let shape = tube(sides: 16, radius: 6, length: length)
        let (corners, _) = smooth(triangles: shape.triangles, lines: shape.lines)

        #expect(corners.count == 96)
        for corner in corners {
            let out = Point(corner.place.x, 0, corner.place.z) / 6

            // The way a side is cut adds or takes a normal at its corners, so only the angles count.
            #expect(abs(dot(corner.normal, out)) > 0.99999)
        }
    }

    @Test("Triangles round a tube share their vertices")
    func tubeSharesVertices() {
        let shape = tube(sides: 48, radius: 6, length: 1)
        let (corners, _) = smooth(triangles: shape.triangles, lines: [])
        let kinds = Set(corners.map { [$0.place.x, $0.place.y, $0.place.z, $0.normal.x, $0.normal.y, $0.normal.z] })

        #expect(kinds.count == 96)
    }

    @Test("A flat fan of uneven triangles has one normal and shares its middle")
    func flatFan() {
        let middle = Point(0, 0, 0)
        let angles: [Float] = [0, 0.1, 0.4, 1.5, 2.1, 3.3, 3.4, 5.0]
        let rim = angles.map { Point(7 * cos($0), 0, 7 * sin($0)) }
        let fan = rim.indices.map { [middle, rim[$0], rim[($0 + 1) % rim.count]] }
        let (corners, vertexCount) = smooth(triangles: fan, lines: [])

        #expect(vertexCount == rim.count + 1)
        #expect(corners.allSatisfy { abs($0.normal.y) == 1 })
    }

    @Test("A long thin triangle has its normal at its thin corner too")
    func thinCornerHasANormal() {
        let thin = [Point(0, 0, 0), Point(100, 0, 0), Point(100, 0.02, 0)]
        let (corners, _) = smooth(triangles: [thin], lines: [])

        #expect(corners.count == 3)
        #expect(corners.allSatisfy { abs($0.normal.z) == 1 })
    }
}
