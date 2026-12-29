import SwiftUI

struct Shutter:View {
    let state:HomeState
    let media:HomeMedia
    let diameter:CGFloat
    let fire:()->Void
    var body:some View {
        Button(action:fire) {
            media("shutter",state)
                .frame(width:diameter,height:diameter)
                .shadow(color:HomeLayout.ink.opacity(0.35),radius:diameter*0.067,y:diameter*0.046)
                .scaleEffect(state.reduce ? 1 : Pulse(state.wave,camera:state.camera).scale)
                .contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(state.camera ? "拍摄" : "拍照识鱼")
            .accessibilityIdentifier("open-recognition")
    }
}
