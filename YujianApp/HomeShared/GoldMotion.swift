import Foundation

func smooth(_ x: Double) -> Double {
    let u = min(1,max(0,x))
    return u*u*(3-2*u)
}
struct GoldMotion {
    let head,tail,gain,slide: Double
    init(_ tau: Double) {
        func lift(_ lag: Double) -> Double {
            smooth((tau-120-lag)/122)*(1-smooth((tau-558-lag)/176))
        }
        head = lift(0)
        tail = lift(36)
        gain = smooth((tau-278)/85)*(1-smooth((tau-458)/100))
        slide = (tau-418)/112
    }
    static func next(_ t: Double, _ elapsed: Double) -> Double {
        let cap = [120.0,181,278,418,558,646,770].first { $0 > t } ?? 770
        return min(cap,t+max(0,elapsed))
    }
}
struct Pulse {
    let scale,r1,a1,r2,a2: Double
    init(_ t: Double, camera: Bool) {
        let p = min(t/440,1), q = max(0,min(1,(t-160)/380))
        let f = camera ? 0.94 : 1.0
        scale = camera ? 1+0.06*smooth(t/90)*(1-smooth((t-90)/150)) : 1+0.20*smooth(t/120)*(1-smooth((t-380)/160))
        r1 = 1.01+4.05*p*(1.16-0.16*p)
        a1 = f*smooth(t/42)*(1-smooth((t-187)/253))
        r2 = (camera ? 1.04 : 1.19)+3.12*q*(1.14-0.14*q)
        a2 = 0.77*f*smooth((t-160)/49)*(1-smooth((t-292)/248))
    }
}
