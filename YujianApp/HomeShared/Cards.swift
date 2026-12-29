import Foundation
import SwiftUI

struct CatchCard:View {
    let record:HomeRecord
    let state:HomeState
    let u:CGFloat
    let media:HomeMedia
    var tilt:Double = 0
    var body:some View {
        let radius=62*u
        let font=min(1.5,state.fontScale)
        let extra:Double=(record.name.count>6 || record.date.count>15 ? 50:0)+150*(font-1)
        let k=max(-1,min(1,tilt/4.35))
        let height=(732-extra)*u
        VStack(spacing:0) {
            media(record.media,state).frame(width:636*u,height:height).clipped()
            VStack(spacing:4*u) {
                HStack {
                    Text(record.name).font(.system(size:40*u*font,weight:.bold)).lineLimit(2)
                    Spacer()
                    Text(record.date).font(.system(size:28*u*font))
                }
                if record.weight != nil || record.length != nil {
                    Divider()
                    HStack {
                        if let value=record.weight { Text(value).frame(maxWidth:.infinity) }
                        if let value=record.length { Text(value).frame(maxWidth:.infinity) }
                    }.font(.system(size:26*u*font))
                }
            }.padding(.horizontal,38*u).frame(width:636*u,height:(142+extra)*u)
                .background(.ultraThinMaterial)
                .background(LinearGradient(colors:[Color(red:0.80,green:1,blue:0.97),Color(red:0.68,green:0.85,blue:0.86)],startPoint:.top,endPoint:.bottom))
        }
        .clipShape(RoundedRectangle(cornerRadius:radius))
        .overlay {
            ForEach([1,4,7],id:\.self) { i in
                RoundedRectangle(cornerRadius:radius-CGFloat(i)*u)
                    .stroke(i==4 ? HomeLayout.ink.opacity(0.28):Color.white.opacity(0.8),lineWidth:3*u)
                    .padding(CGFloat(i)*u)
            }
        }
         .overlay {
            Path { path in
                path.move(to:CGPoint(x:2*u,y:height-2*u))
                path.addCurve(to:CGPoint(x:634*u,y:height-2*u),control1:CGPoint(x:220*u,y:height-9*u),control2:CGPoint(x:329*u,y:height+20*u))
            }.stroke(Color.white.opacity(0.88),lineWidth:3*u).allowsHitTesting(false)
        }
        .shadow(color:HomeLayout.ink.opacity(0.28),radius:(12+2*abs(k))*u,x:(-7+4*k)*u,y:(9+2*abs(k))*u)
        .shadow(color:HomeLayout.ink.opacity(0.28),radius:(34+4*abs(k))*u,x:(-10+6*k)*u,y:(22+3*abs(k))*u)
    }
}
struct CatchCarousel:View {
    let state:HomeState
    let l:HomeLayout
    let media:HomeMedia
    let send:(HomeAction)->Void
    @State private var drag=0.0
    @State private var sampleX=0.0
    @State private var sampleT=Date.distantPast
    @State private var velocity=0.0
    func edge(_ delta:Int)->some View {
        Button {
            let i=state.selected+delta
            if state.records.indices.contains(i) {send(.select(state.records[i].id))}
        } label: {
            Color.white.opacity(0.001).frame(width:min(48,(l.width-636*l.card)/2),height:690*l.card).contentShape(Rectangle())
        }.accessibilityLabel(delta>0 ? "下一条鱼获":"上一条鱼获")
    }
    var body:some View {
        let pitch=693*l.card
        let page=drag==0 ? state.demoTime.map { state.selected==1 ? smooth($0/440) : 1-smooth($0/440) } ?? Double(state.selected) : Double(state.selected)+drag
        let pivot = min(state.records.count, max(0, Int(page)))
        let start = max(0,pivot-2)
        let end = min(state.records.count,pivot+3)
        let visible = Array(state.records[start..<end])
        ZStack {
            ForEach(visible) { row in
                let i = start + (visible.firstIndex { $0.id == row.id } ?? 0)
                let d=Double(i)-page
                if abs(d)<1.8 {
                    let u=smooth(abs(d))
                    CatchCard(record:row,state:state,u:l.card,media:media,tilt:(d<0 ? -5:5)*u)
                        .scaleEffect(1-0.098*u)
                        .rotationEffect(.radians((d<0 ? -1:1)*0.0873*u))
                        .contentShape(Rectangle())
                        .onTapGesture { send(i==state.selected ? .detail(row.id):.select(row.id)) }
                        .offset(x:pitch*d,y:l.card*(14*u+28*u*(1-u)))
                        .zIndex(2-abs(d))
                }
            }
        }
        .frame(width:l.width,height:910*l.card)
        .contentShape(Rectangle())
        .overlay {
            HStack {
                if state.selected>0 { edge(-1) }
                Spacer()
                if state.selected+1<state.records.count { edge(1) }
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance:state.lab ? 3:pitch*7/288).onChanged { v in
            if !state.deferDrag && abs(v.translation.width)>abs(v.translation.height) {
                if sampleT==Date.distantPast {send(.interrupt)}
                let dt=Date.now.timeIntervalSince(sampleT)
                let dx=sampleX-v.translation.width
                velocity = dt>0 && dt<0.09 ? dx/pitch/dt : 0
                sampleT=Date.now
                sampleX=v.translation.width
                drag=max(-1,min(1,-v.translation.width/pitch))
            }
        }.onEnded { v in
            let fast=Date.now.timeIntervalSince(sampleT)<(state.lab ? 0.085:0.09) && abs(velocity)>(state.lab ? 320/pitch:0.85)
            let distance=state.deferDrag ? -v.translation.width/pitch:drag
            let amount=fast ? velocity:distance
            let delta=abs(v.translation.width)>abs(v.translation.height) && (fast || abs(distance)>(state.lab ? 0.5:0.30)) ? (amount>0 ? 1:-1):0
            sampleT=Date.distantPast;velocity=0
            let target=max(0,min(state.records.count-1,state.selected+delta))
            let gap=abs(Double(target-state.selected)-drag)
            let seconds=state.lab ? max(0.105,0.3*sqrt(gap)):(gap>0.84 ? 0.455:0.28)
            withAnimation(state.reduce || state.deferDrag ? nil : .easeOut(duration:seconds)) {
                drag=0
                if target != state.selected { send(.select(state.records[target].id)) }
            }
        })
    }
}
