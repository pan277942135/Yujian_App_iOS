import Foundation

/// Binary support is measured in the same upright top-left grid as the detector.
enum ContourQuality {
    enum Rejection: String, Error { case dimensions, empty, clipped, association, fragmented, axis }
    static func validate(_ alpha: [UInt8], width w: Int, height h: Int,
                         x: Range<Int>, y: Range<Int>) throws {
        guard (13...780).contains(w), (13...780).contains(h), alpha.count == w*h,
              !x.isEmpty, !y.isEmpty, x.lowerBound >= 0, y.lowerBound >= 0,
              x.upperBound <= w, y.upperBound <= h else { throw Rejection.dimensions }
        var count = 0, inside = 0, first = 0
        for i in alpha.indices where alpha[i] > 180 {
            let u = i % w, v = i / w
            guard u > 0, v > 0, u < w-1, v < h-1 else { throw Rejection.clipped }
            if x.contains(u) && y.contains(v) { inside += 1 }
            count += 1
            first = i
        }
        guard count > 400 else { throw Rejection.empty }
        let area = x.count * y.count
        guard count*200 >= w*h, count*5 <= w*h*4, inside*4 >= area,
              inside*10 >= count*9, inside*5 >= area+count-inside else { throw Rejection.association }
        var pending = [first], seen = [Bool](repeating: false, count: alpha.count)
        seen[first] = true
        var reached = 0
        while let i = pending.popLast() {
            reached += 1
            for n in [i-1,i+1,i-w,i+w] where !seen[n] && alpha[n] > 180 {
                seen[n] = true
                pending.append(n)
            }
        }
        guard reached == count else { throw Rejection.fragmented }
        guard let axis = FishAxis(alpha, w: w, h: h), axis.length > axis.breadth*1.35,
              axis.limit > 0 else { throw Rejection.axis }
    }
}
