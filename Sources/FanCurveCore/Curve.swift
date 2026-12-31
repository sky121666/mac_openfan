import Foundation

public struct FanCurve: Sendable {
    public let points: [CurvePoint]

    public init(points: [CurvePoint]) {
        precondition(!points.isEmpty)
        self.points = points.sorted { $0.tempC < $1.tempC }
    }

    /// Piecewise-linear interpolation. Clamps to the first/last point.
    public func rpm(for temperature: Double) -> Double {
        let first = points[0]
        let last = points[points.count - 1]
        if temperature <= first.tempC { return first.rpm }
        if temperature >= last.tempC { return last.rpm }
        for i in 1..<points.count {
            let a = points[i - 1]
            let b = points[i]
            if temperature <= b.tempC {
                let span = b.tempC - a.tempC
                if span <= 0 { return b.rpm }
                let t = (temperature - a.tempC) / span
                return a.rpm + t * (b.rpm - a.rpm)
            }
        }
        return last.rpm
    }

}
