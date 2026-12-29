import SwiftUI

struct HomeScene:View {
    let state:HomeState
    let media:HomeMedia
    let send:(HomeAction)->Void
    var body:some View {
        GeometryReader { geo in
            if geo.size.height < HomeLayout.minimumHeight {
                ScrollView { content(HomeLayout(CGSize(width:geo.size.width,height:HomeLayout.minimumHeight))) }
            } else {
                content(HomeLayout(geo.size))
            }
        }
    }
    func content(_ l:HomeLayout)->some View {
            let full = !state.records.isEmpty && !state.camera
            return ZStack {
                if state.load != .ready {
                    VStack(spacing:20) {
                        if state.load == .loading {ProgressView("正在读取本机档案…")}
                        else {
                            Text("档案暂时无法读取")
                            Button("重新读取"){send(.retry)}.frame(height:48)
                        }
                        Button("从相册选择"){send(.album)}.frame(height:48)
                    }.padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:20))
                } else if full {
                    PopulatedHome(l:l,state:state,media:media,send:send)
                } else {
                    EmptyHome(l:l,state:state,media:media,send:send)
                }
                Shutter(state:state,media:media,diameter:max(52,l.unit*(full ? 192:198.317))) {
                    send(.camera)
                }.position(x:l.width/2,y:full ? l.shutter:l.height*707/810)
            }
            .frame(width:l.width,height:l.height)
            .foregroundColor(HomeLayout.ink)
            .buttonStyle(.plain)
            .frame(maxWidth:.infinity)
            .background {
                if state.camera {
                    Color.black.ignoresSafeArea()
                    VStack(spacing:0) {
                        Spacer()
                        media("calm",state).frame(height:l.height*430/1864)
                    }
                } else {
                    media(state.load != .ready || full ? "aqua":"lake",state).ignoresSafeArea()
                }
            }
    }
}
struct EmptyHome:View {
    let l:HomeLayout
    let state:HomeState
    let media:HomeMedia
    let send:(HomeAction)->Void
    var body:some View {
        ZStack {
            if state.camera {
                Button("‹ 返回") {send(.back)}.foregroundColor(.white).frame(width:85,height:48).position(x:50,y:36)
                Text("拍照识鱼").font(.headline).foregroundColor(.white).position(x:l.width/2,y:36)
                Label("等待相机画面",systemImage:"camera").foregroundColor(.white).font(.subheadline)
            } else {
                media("dawn_title",state).frame(width:616*l.unit,height:308*l.unit)
                    .accessibilityLabel("从第一条鱼开始").accessibilityIdentifier("home-brand-title")
                    .position(x:l.width/2,y:l.height*328/1864)
                Button { send(.guide) } label: {Text("鱼鉴").font(.subheadline).frame(width:56,height:48)}
                    .position(x:36,y:32)
                Button { send(.archive) } label: {Text("我的鱼获").font(.subheadline).frame(width:90,height:48)}
                    .accessibilityIdentifier("open-catch-archive").position(x:l.width-52,y:32)
                Button("拍照识鱼") {send(.camera)}.font(.system(size:38*l.unit,weight:.semibold))
                    .frame(height:48).position(x:l.width/2,y:l.height*1441/1864)
            }
            Button {send(.album)} label: {
                Label("从相册选择",systemImage:"photo").font(.system(size:max(14,32*l.unit),weight:.medium))
                    .frame(height:44)
            }.position(x:l.width/2,y:l.albumY)
        }
    }
}
struct PopulatedHome:View {
    let l:HomeLayout
    let state:HomeState
    let media:HomeMedia
    let send:(HomeAction)->Void
    func stat(_ value:Int,_ label:String,_ action:HomeAction)->some View {
        Button { send(action) } label: {
            VStack(spacing:4) {
                Text(String(value)).font(.system(size:54*l.unit,weight:.bold))
                Text(label).font(.system(size:30*l.unit))
            }.frame(maxWidth:.infinity,minHeight:48)
        }
    }
    var body:some View {
        let u=l.unit, w=l.width, h=l.height
        ZStack {
            media("brand_wordmark",state).frame(width:151*u,height:69*u)
                .accessibilityLabel("渔见").accessibilityIdentifier("home-brand-title")
                .position(x:134*w/844,y:145*h/1864)
            media("brand_stroke",state).frame(width:166*u,height:35*u).position(x:135*w/844,y:192*h/1864)
            Button {send(.profile)} label: {
                ZStack {
                    Circle().fill(Color.white.opacity(0.8)).frame(width:66*u,height:66*u)
                    Circle().fill(HomeLayout.ink).frame(width:21*u,height:21*u).offset(y:-10*u)
                    Capsule().fill(HomeLayout.ink).frame(width:39*u,height:17*u).offset(y:14*u)
                }.frame(width:48,height:48)
            }.accessibilityLabel("账号").position(x:746*w/844,y:144*h/1864)
            HStack(spacing:0) {
                stat(state.species,"累计鱼种",.guide)
                stat(state.records.count,"累计鱼获",.archive)
                stat(state.days,"记录天数",.days)
            }.frame(width:w*741/844).position(x:w/2,y:l.statisticsY)
            HStack {
                Text("我的鱼获").font(.system(size:40*u,weight:.bold))
                Spacer()
                Button { send(.archive) } label: {
                    Text("全部 ›").font(.system(size:32*u))
                        .frame(width:l.allButton.width,height:l.allButton.height)
                        .contentShape(Rectangle())
                }.accessibilityIdentifier("open-catch-archive")
            }.frame(width:w*740/844).position(x:w/2,y:l.section).zIndex(3)
            CatchCarousel(state:state,l:l,media:media,send:send)
                .frame(width:w,height:l.deck.height).position(x:w/2,y:l.center)
            if state.records.count>1 {
                HStack(spacing:18*u) {
                    ForEach(0..<min(9,state.records.count),id:\.self) { i in
                        let active = i == state.selected-max(0,min(state.selected-4,state.records.count-9))
                        Capsule().fill(active ? Color.teal : Color.teal.opacity(0.4))
                            .frame(width:(active ? 32:14)*u,height:14*u)
                    }
                }.position(x:w/2,y:h*1412/1864)
            }
            Button("拍照识鱼"){send(.camera)}.font(.system(size:34*u,weight:.semibold))
                .frame(height:44).position(x:w/2,y:l.captionY)
        }
    }
}
