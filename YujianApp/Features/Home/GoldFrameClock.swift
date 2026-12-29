/// Advances on actual monotonic deltas. A long gap must not skip a protected phase entirely.
enum GoldFrameClock {
    static func sample(_ current: Double, interval: Double) -> Double {
        let delta = max(0, interval)
        return delta > 50 ? GoldMotion.next(current, delta) : min(770, current + delta)
    }
}
