//
//  OutOfViewTests.swift
//  UnitTests
//
//  A renderer leaves out what aabbIsOutOfView says is out of view, so it must
//  never say so of a box that shows.
//
//  Created by Sergey Slobodenyuk on 2026-11-30.
//

import Testing
import LDrawCore

@Suite("Boxes out of view")
struct OutOfViewTests {

    /// Leaves a box where it is, so the view goes from -1 to 1.
    private let unchanged: [Float] = [1, 0, 0, 0,
                                      0, 1, 0, 0,
                                      0, 0, 1, 0,
                                      0, 0, 0, 1]

    /// Seen from the origin along negative z, 45 degrees to each side.
    private var perspective: [Float] {
        var matrix = [Float](repeating: 0, count: 16)
        buildFrustumMatrix(&matrix, -1, 1, -1, 1, 1, 100)
        return matrix
    }

    private func box(x: ClosedRange<Float>, y: ClosedRange<Float>, z: ClosedRange<Float>) -> [Float] {
        [x.lowerBound, y.lowerBound, z.lowerBound, x.upperBound, y.upperBound, z.upperBound]
    }

    // MARK: - Sides

    @Test("A box past one side is out of view", arguments: [
        (-3 ... -2, -0.5 ... 0.5),
        (2 ... 3, -0.5 ... 0.5),
        (-0.5 ... 0.5, -3 ... -2),
        (-0.5 ... 0.5, 2 ... 3),
    ] as [(ClosedRange<Float>, ClosedRange<Float>)])
    func boxPastASide(x: ClosedRange<Float>, y: ClosedRange<Float>) {
        #expect(aabbIsOutOfView(box(x: x, y: y, z: 0...1), unchanged, 1, 1))
    }

    @Test("A box across one side is in view", arguments: [
        (-3 ... -0.5, -0.5 ... 0.5),
        (0.5 ... 3, -0.5 ... 0.5),
        (-0.5 ... 0.5, -3 ... -0.5),
        (-0.5 ... 0.5, 0.5 ... 3),
    ] as [(ClosedRange<Float>, ClosedRange<Float>)])
    func boxAcrossASide(x: ClosedRange<Float>, y: ClosedRange<Float>) {
        #expect(!aabbIsOutOfView(box(x: x, y: y, z: 0...1), unchanged, 1, 1))
    }

    @Test("A box around the whole view is in view")
    func boxAroundTheView() {
        #expect(!aabbIsOutOfView(box(x: -9...9, y: -9...9, z: -9...9), unchanged, 1, 1))
    }

    // MARK: - Reach

    @Test("Each reach keeps what is just past its own sides")
    func reachKeepsWhatIsNear() {
        let beside = box(x: 1.05...1.2, y: -0.5...0.5, z: 0...1)
        let above = box(x: -0.5...0.5, y: 1.05...1.2, z: 0...1)

        #expect(aabbIsOutOfView(beside, unchanged, 1, 1.1))
        #expect(!aabbIsOutOfView(beside, unchanged, 1.1, 1))
        #expect(aabbIsOutOfView(above, unchanged, 1.1, 1))
        #expect(!aabbIsOutOfView(above, unchanged, 1, 1.1))
    }

    // MARK: - Perspective

    @Test("A box behind the eye is out of view")
    func boxBehindTheEye() {
        #expect(aabbIsOutOfView(box(x: -1...1, y: -1...1, z: 5...10), perspective, 1, 1))
    }

    /// Its far end is past the left side. Dividing by w would put its near end,
    /// behind the eye on the right, past the left side too.
    @Test("A wall across the view that ends behind the eye is in view")
    func wallThatEndsBehindTheEye() {
        var turn = [Float](repeating: 0, count: 16)
        var move = [Float](repeating: 0, count: 16)
        var placed = [Float](repeating: 0, count: 16)
        var toClip = [Float](repeating: 0, count: 16)
        buildRotationMatrix(&turn, -21.8, 0, 1, 0)
        buildTranslationMatrix(&move, 0, 0, -1)
        multMatrices(&placed, move, turn)
        multMatrices(&toClip, perspective, placed)

        #expect(!aabbIsOutOfView(box(x: -10.8...10.8, y: -0.1...0.1, z: -0.01...0.01), toClip, 1, 1))
    }

    @Test("A box beside the eye that reaches into view is in view")
    func boxFromBesideTheEyeIntoView() {
        #expect(!aabbIsOutOfView(box(x: 2...3, y: -1...1, z: -50...10), perspective, 1, 1))
        #expect(!aabbIsOutOfView(box(x: -3 ... -2, y: -1...1, z: -50...10), perspective, 1, 1))
    }

    @Test("A box around the eye is in view")
    func boxAroundTheEye() {
        #expect(!aabbIsOutOfView(box(x: -1...1, y: -1...1, z: -10...10), perspective, 1, 1))
    }

    /// Places points all through turned and moved boxes. None may show in a
    /// box that is said to be out of view.
    @Test("No box with a point in view is out of view")
    func noVisiblePointIsLeftOut() {
        var random = Numbers(state: 20261130)
        var leftOut = 0
        var kept = 0

        for _ in 0..<4000 {
            let low = [random.next(-20, 20), random.next(-20, 20), random.next(-20, 20)]
            let high = low.map { $0 + random.next(0.1, 15) }
            let candidate = low + high

            var turn = [Float](repeating: 0, count: 16)
            var move = [Float](repeating: 0, count: 16)
            var placed = [Float](repeating: 0, count: 16)
            var toClip = [Float](repeating: 0, count: 16)
            buildRotationMatrix(&turn, random.next(0, 360), random.next(-1, 1), random.next(-1, 1), 1)
            buildTranslationMatrix(&move, random.next(-30, 30), random.next(-30, 30), random.next(-60, 20))
            multMatrices(&placed, move, turn)
            multMatrices(&toClip, perspective, placed)

            let isOut = aabbIsOutOfView(candidate, toClip, 1, 1)
            isOut ? (leftOut += 1) : (kept += 1)

            if isOut {
                #expect(!hasPointInView(candidate, toClip))
            }
        }

        // Both answers have to come up, or the check above proves nothing.
        #expect(leftOut > 500)
        #expect(kept > 500)
    }

    private func hasPointInView(_ box: [Float], _ matrix: [Float]) -> Bool {
        let steps = 6

        for i in 0...steps {
            for j in 0...steps {
                for k in 0...steps {
                    let at = [i, j, k].map { Float($0) / Float(steps) }
                    var point = [box[0] + (box[3] - box[0]) * at[0],
                                 box[1] + (box[4] - box[1]) * at[1],
                                 box[2] + (box[5] - box[2]) * at[2],
                                 1]
                    applyMatrixInPlace(&point, matrix)

                    if point[3] > 0, abs(point[0]) <= point[3], abs(point[1]) <= point[3] {
                        return true
                    }
                }
            }
        }
        return false
    }

    /// The same numbers on every run.
    private struct Numbers {
        var state: UInt64

        mutating func next(_ low: Float, _ high: Float) -> Float {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return low + (high - low) * Float(state >> 40) / Float(1 << 24)
        }
    }
}
