import SwiftUI

struct CameraSurface:View {
    let started:TimeInterval?
    let shoot:()->Void
    let cancel:()->Void
    let flash:()->Void
    @State private var fired:TimeInterval?
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @State private var interrupted=false
    @State private var done=false

    var body:some View {
        GeometryReader { geo in
            let w=geo.size.width,h=geo.size.height
            let l=HomeLayout(geo.size)
            TimelineView(.animation(paused:done || interrupted || reduce || (fired ?? started)==nil)) { tick in
                let now=ProcessInfo.processInfo.systemUptime
                let elapsed=(now-(fired ?? started ?? (now-1)))*1000
                let state=HomeState(camera:fired != nil,wave:interrupted || reduce ? 540:min(540,elapsed),reduce:reduce)
                ZStack {
                    NativeWater(key:"calm",state:state)
                        .mask(LinearGradient(stops:[.init(color:.clear,location:0.715),
                            .init(color:.white,location:0.77)],startPoint:.top,endPoint:.bottom))
                        .allowsHitTesting(false)
                    HStack {
                        Button("取消",action:cancel).frame(minWidth:52,minHeight:48)
                        Spacer()
                        Button("闪光灯",action:flash).frame(minWidth:64,minHeight:48)
                    }.foregroundColor(.white).padding(.horizontal,18).position(x:w/2,y:geo.safeAreaInsets.top+36)
                    Shutter(state:state,media:{ key,s in AnyView(NativeWater(key:key,state:s)) },
                        diameter:max(52,l.unit*198.317)) {
                            guard fired==nil else {return}
                            interrupted=false;done=false
                            fired=ProcessInfo.processInfo.systemUptime
                            shoot()
                        }.position(x:w/2,y:h*707/810)
                }.onChange(of:tick.date) { _,_ in if elapsed>=540 { done=true } }
            }
        }.onChange(of:phase) { _, next in if next != .active {interrupted=true} }
    }
}
