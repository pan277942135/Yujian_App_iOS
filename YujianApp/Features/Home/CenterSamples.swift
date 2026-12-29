/// Require three presented samples at the optical center. Motion, missing
/// layers and a lost window invalidate the consecutive-frame count.
struct CenterSamples {
    private var previous: Double?
    private var count = 0
    mutating func observe(_ offset: Double?) -> Bool {
        guard let offset, offset.isFinite, abs(offset) <= 1 else {
            previous = nil
            count = 0
            return false
        }
        count = previous.map { abs($0-offset) <= 0.25 } == true ? count+1 : 1
        previous = offset
        return count == 3
    }
}
