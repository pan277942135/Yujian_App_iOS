import SwiftUI

/// Native compositing leaf. The preview keeps a static environment to avoid
/// replaying the indexed image decoder on every ambient update.
struct Ambience:View {
    let lake:Bool
    let economy:Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var elapsed=0.0
    @State private var previous=0.0
    private let lanes:[[Double]]=[
        [0,69,1385,55,1190,1864,25,5,14,0.21,8.2],
        [1,99,1587,48,1215,1864,22,5,13,2.43,7.1],
        [0,24,282,35,75,612,9,3,5,1.91,6.2],
        [1,24,414,39,100,606,11,3,5,4.1,7.9]
    ]
    var body:some View {
        TimelineView(.animation(minimumInterval:lake ? 1.0/20 : 1.0/30,paused:reduced || economy || phase != .active)) { tick in
            Canvas { ctx,size in
                let w=size.width,h=size.height
                let u=max(w/841,h/1870)
                let t=reduced || economy ? 0:elapsed
                func layer(_ name:String,_ x:Double,_ y:Double,_ width:Double,_ height:Double,_ alpha:Double) {
                    var copy=ctx
                    copy.opacity=alpha
                    let frame=CGRect(x:w/2+(x-420.5)*u,y:h/2+(y-935)*u,width:width*u,height:height*u)
                    copy.draw(Image("R1_"+name),in:frame)
                }
                if lake {
                    let a=sin(t*2*Double.pi/3.62)
                    layer("dawn_patch",606,976,47,213,1)
                    layer("dawn_stem",606,976+2*a,47,112,1)
                    layer("dawn_reflection",606,1087+2*a,47,102,0.90+0.09*a)
                    layer("dawn_mist_0",94+10*sin(t/6),585,560,133,0.21)
                    layer("dawn_mist_1",222-15*sin(t/8),672,711,171,0.23)
                    layer("dawn_mist_2",92+12*sin(t/5),771,871,113,0.28)
                    layer("dawn_lake_caustic",0,0,841,1870,0.14+0.08*a)
                } else if !reduced {
                    let s=min(w/844,h/1864)
                    for lane in lanes {
                        let top=lane[4],bottom=lane[5],span=bottom-top
                        for i in 0..<Int(lane[7]) {
                            let base=lane[2]+[0.0,48,75,118,142][i]-lane[3]*t
                            let y=top+(base-top).truncatingRemainder(dividingBy:span)
                            let v=y<top ? y+span:y
                            let x=lane[1]+[0.0,12,3,19,10][i]+lane[8]*sin(t*2*Double.pi/lane[10]+lane[9]+Double(i))
                            let r=lane[6]*s*[1.0,0.51,0.22,0.31,0.16][i]
                            let depth=i%3
                            var copy=ctx
                            copy.opacity=smooth(min(v-top,bottom-v)/70)*[0.97,0.86,0.70][depth]
                            let name=["near","mid","far"][depth]
                            let pos=lane[0]==1 ? w-x*s:x*s
                            copy.draw(Image("R1_bub_"+name+"_fallback"),in:CGRect(x:pos-r,y:v*h/1864-r,width:2*r,height:2*r))
                        }
                    }
                }
            }.onChange(of:phase) { _,_ in previous=0 }.onChange(of:tick.date) { _,_ in
                let now=ProcessInfo.processInfo.systemUptime
                if previous>0 {elapsed+=min(0.08,max(0,now-previous))}
                previous=now
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
