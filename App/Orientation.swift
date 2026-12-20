import Foundation

/// Quarter turns applied inside a portrait player. Two consecutive readings
/// prevent a shake or a diagonal tilt from flipping the controls.
struct Tilt {
    private(set) var turns = 0
    private var pending: Int?

    mutating func sample(x: Double, y: Double) {
        let candidate: Int
        if abs(x) > 0.68 && abs(x) > abs(y) + 0.18 {
            candidate = x < 0 ? 1 : -1
        } else if y < -0.68 && abs(y) > abs(x) + 0.18 {
            candidate = 0
        } else {
            pending = nil
            return
        }
        if pending == candidate { turns = candidate }
        pending = candidate
    }
}

func previewCenter(width: CGFloat, imageWidth: CGFloat, fraction: Double) -> CGFloat {
    min(width - imageWidth / 2, max(imageWidth / 2, width * fraction))
}
