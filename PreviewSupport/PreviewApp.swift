import SwiftUI
import Foundation
@main struct R1App:App {
    var body:some Scene {WindowGroup { Review() }}
}
struct Review:View {
    @State var scene=0
    @State var route=""
    @State var id="qing"
    @State var tools=false
    @State var compact=false
    @State var load=ArchivePhase.ready
    @State var wave=false
    @State var time=1210.0
    @State var playing=false
    @State var slow=false
    @State var raw=false
    @State var depth=true
    @State var energy=2
    @State var optics=true
    @State var zoom=false
    @State var last=Date.now
    @State var from=0
    var length: Double {wave ? 540:1210}
    let samples=[
        HomeRecord(id:"qing",name:"青鱼",date:"6月8日 06:40",media:"qing",weight:"重量  3.2 kg",length:"长度  58 cm"),
        HomeRecord(id:"gui",name:"鳜鱼",date:"5月2日 17:22",media:"gui",length:"长度  32 cm")
    ]
    func handle(_ a:HomeAction) {
        switch a {
        case .retry: load = .ready
        case .interrupt: playing=false;time=length
        case .select(let s): id=s;time=length;playing=false
        case .camera: if tools {wave=true;play(0)} else if scene==2 { route="识鱼" } else {from=scene;scene=2}
        case .back: scene=from
        case .archive,.days: route="手账"
        case .detail: if tools {wave=false;play(440)} else {route="详情"}
        case .guide: route="鱼鉴"
        case .album: route="识鱼"
        default: route="预览样例 · 未连接账号"
        }
    }
    func play(_ t:Double) {
        time=t;last=Date.now;playing=true;raw=false
    }
    func jump(_ t:Double) {
        playing=false;time=max(0,min(length,t))
    }
    func change(_ n:Int) {
        scene=n;load = .ready
        if !tools {wave=n != 1;time=length}
        if n != 1 && !wave {wave=true;time=540}
        playing=false
    }
    func surface(_ t:Double)->some View {
        var state=HomeState(load:load,records:scene==1 ? samples:[],selectedID:id,species:2,days:2,camera:scene==2,
            wave:tools && wave ? t:540,demoTime:tools && !wave ? t:nil,strength:raw ? 0:[0,0.53,1][energy],
            depth:depth && !raw,optics:optics,lab:tools,deferDrag:true)
        state.selectedOffset = samples.firstIndex { $0.id == id } ?? 0
        return HomeScene(state:state,media:{ key,s in AnyView(Bitmap(name:key,state:s,compact:compact)) },send:handle)
            .scaleEffect(zoom && tools ? 2:1,anchor:wave ? .bottom:.center)
    }
    var stage:String {
        if wave { return time>=540 ? "复原":(time<160 ? "主波":"双波") }
        if time<440 {return "换卡"}
        if time<=560 {return "停稳"}
        if time<=718 {return "探出"}
        if time<998 {return "流金"}
        return time>=1210 ? "原照":"回落"
    }
    var controls:some View {
        VStack(spacing:2) {
            HStack {
                Button("翻卡"){scene=1;wave=false;jump(1210)}
                Button("双波"){load = .ready;wave=true;jump(540)}
                Text(stage+" \(Int(time)) ms").font(.caption.monospaced())
                Button(zoom ? "还原":"2×"){zoom.toggle()}
                Button(slow ? "¼×":"1×"){slow.toggle();playing=false}
            }
            Slider(value:Binding(get:{time},set:{jump($0)}),in:0...length).padding(.horizontal,12)
            HStack {
                ForEach(wave ? [0,92,230,400,540]:[220,440,718,858,1080,1210],id:\.self) { n in
                    Button(String(n)){jump(Double(n))}
                }
            }
            HStack {
                Button("−帧"){jump(time-(wave ? 16.667:16))}
                Button(playing ? "暂停":"播放"){if playing {playing=false} else {play(time>=length ? 0:time)}}
                Button("+帧"){jump(time+(wave ? 16.667:16))}
                Button(wave ? "重播":"重播当前鱼"){play(wave ? 0:440)}
                if wave {Button(optics ? "折射开":"折射关"){optics.toggle()}}
            }
            if !wave {
                HStack {
                    Button(raw ? "看动效":"原图"){playing=false;raw.toggle()}
                    Button(depth ? "立体开":"立体关"){depth.toggle()}
                    Button(["高光关","自然","增强"][energy]){energy=(energy+1)%3}
                    Button("异常"){load = .failed;jump(1210)}
                    Button("换鱼"){id=id=="gui" ? "qing":"gui";jump(440)}
                }
            }
        }.font(.caption)
    }
    var scenePanel:some View {
        VStack(spacing:0) {
            if playing {
                TimelineView(.periodic(from:.now,by:0.05)) { tick in
                    surface(time).onChange(of:tick.date) { now in
                        let dt=max(0,now.timeIntervalSince(last))*(slow ? 250:1000)
                        time=wave ? min(540,time+dt):(time<440 ? min(440,time+dt):440+GoldFrameClock.sample(time-440, interval:dt))
                        last=now
                        if time>=length {playing=false}
                    }
                }
            } else {surface(time)}
            HStack(spacing:12) {
                Button("空首页"){change(0)}
                Button("有鱼获"){change(1)}
                Button("拍照页"){change(2)}
                Button(tools ? "收起样例":"实验室"){tools.toggle();load = .ready;playing=false;if scene != 1 {wave=true;time=540}}
            }.font(.subheadline).frame(maxWidth:.infinity,minHeight:32)
            if !tools {
                HStack(spacing:12) {
                    Text("R2.0 收尾版 · 预览样例").foregroundColor(HomeLayout.ink)
                    Button(compact ? "切回标准图":"切换轻量图") { compact.toggle() }
                }.font(.caption2)
            }
            if tools {controls}
        }.background(Color.white)
    }
    var body:some View {
        VStack(spacing:0) {
            if route.isEmpty {
                scenePanel
            } else {
                Button("‹ 返回首页"){route=""}.frame(height:48)
                if route=="手账" { CatchArchiveView() }
                else if route=="鱼鉴" { FishGuideView() }
                else if route=="识鱼" { RecognitionView() }
                else if route=="详情" {
                    NavigationStack { CatchDetailView(record:examples[id=="qing" ? 0:1]) }
                } else {Text(route); Spacer()}
            }
        }
    }
}
