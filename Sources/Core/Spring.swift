import Foundation

/// A damped spring, integrated in small fixed sub-steps so it behaves the same at 60 and 120 Hz.
/// Under-damped settings overshoot and settle, which gives the orb its jelly feel.
struct Spring {
    var value: Double
    var velocity: Double = 0
    var target: Double
    var stiffness: Double
    var damping: Double

    init(value: Double, target: Double? = nil, stiffness: Double = 900, damping: Double = 27) {
        self.value = value
        self.target = target ?? value
        self.stiffness = stiffness
        self.damping = damping
    }

    var isSettled: Bool {
        return abs(target - value) < 0.0008 && abs(velocity) < 0.0008
    }

    mutating func step(_ dt: Double) {
        guard dt > 0 else { return }
        let substep = 1.0 / 240.0
        var remaining = dt
        while remaining > 1e-9 {
            let h = min(substep, remaining)
            let acceleration = stiffness * (target - value) - damping * velocity
            velocity += acceleration * h
            value += velocity * h
            remaining -= h
        }
        if isSettled { snap() }
    }

    mutating func snap() {
        value = target
        velocity = 0
    }
}
