import Foundation

func bell(_ x:Double)->Double { exp(-x*x) }
struct Lens {
    var dx=0.0,dy=0.0,light=0.0
    init(x:Double,y:Double,p:Pulse) {
        let r=sqrt(x*x+y*y)
        guard r>=1,r<=5.88,y >= -2.84 else {return}
        let nx=x/r, ny=y/r, inc=nx*0.62-ny*0.7846, lit=0.5+inc*0.5
        let glint=bell((inc-1)*19)+0.25*bell((inc+1)*13)
        let k=(p.r1+p.r2)/2
        let twist=0.010*sin(4.2*nx+2.3*ny+k)+0.005*sin(6*ny-8.1*nx-1.45*k)
        let d=r+(r-1)*(0.038*ny*ny+twist)
        let mask=smooth((r-1.006)/0.164)*smooth((y+2.84)/0.70)
        for (edge,gain) in [(p.r1,p.a1),(p.r2,p.a2)] {
            let s=d-edge
            if s < -1.83 || s>0.62 || gain<=0 { continue }
            let lens=bell((s+0.38)*1.82),lip=bell((s-0.057)*6.8),outer=bell((s-0.138)*4.9)
            let rim=bell((s+0.012)*54),thin=bell((s-0.009)*45),focus=bell((s+0.143)*6.6)
            let shift=mask*gain*(0.168*lens-0.026*outer-0.068*lip)
            let shade=(0.074+0.083*lit)*lens+(0.075-0.034*lit)*lip+(0.060+0.198*(1-lit))*thin
            let face=0.024*outer+(0.036+0.095*lit)*focus
            let shine=rim*(0.065+0.26*lit*lit+0.38*glint)+0.116*glint*focus
            dx+=nx*shift;dy+=ny*shift;light+=mask*gain*(face+shine-shade)
        }
    }
}
struct FishProjection {
    let x,y:Double
    init(x:Double,y:Double,a:Double,wide:Bool,directed:Bool,unit:Double,limit:Double,m:GoldMotion) {
        let u=directed ? smooth((a-0.095)/0.81):0
        let depth:Double=directed ? (wide ? 166:134):36
        let z=(m.head+(m.tail-m.head)*u)*depth*limit*(1-0.55*u)
        let scale=815/(815-z)
        let drift:Double=wide ? -6:5
        self.x=x*scale+(directed ? unit*limit*(drift*m.head*(1-u)+7*sin(3.14*u)*(m.head-m.tail)):0)
        self.y=y*scale-(directed ? 10*unit*limit*m.head*(1-u):0)
    }
}
struct GoldSurface {
    static let lut=(0...351).map {bell(Double($0)/66)+0.14*bell(Double($0)/149)}
    static func sample(a:Double,b:Double,wide:Bool,facet:Double,texture:Double,ridge:Double,m:GoldMotion)->Double {
        guard a>=0.065,a<=0.9,abs(b)<=0.43,m.gain>0 else {return 0}
        let curve=wide ? 0.77*(a-0.32)-2.9*(a-0.32)*(a-0.32) : -0.36+0.44*(a-0.24)+0.12*sin(8*a-1.9)-1.64*(a-0.32)*(a-0.32)
        let phase=b*2.62+curve+0.045*sin(a*91+b*38)+0.16*(ridge-0.5)+0.22*(texture-0.5)
        let i=Int(abs((phase*256).rounded()-m.slide*256))
        guard i<352 else {return 0}
        let body=wide ? 0.88*bell((a-0.28)/0.16)+0.35*bell((a-0.52)/0.21):0.85*bell((a-0.29)/0.24)+0.34*bell((a-0.58)/0.23)
        return m.gain*lut[i]*body*smooth((0.43-abs(b))/0.11)*(0.035+facet*facet*(0.27+texture*0.88)+0.11*ridge*ridge+0.024*texture*facet)
    }
}
