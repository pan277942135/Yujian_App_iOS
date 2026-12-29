import SwiftUI
import Foundation
import ImageIO
import CoreGraphics

struct Tile {
    let x,y,right,bottom,left,top,r,b: CGFloat
    let source:String
    init(_ x:CGFloat,_ y:CGFloat,_ right:CGFloat,_ bottom:CGFloat,_ left:CGFloat,_ top:CGFloat,_ r:CGFloat,_ b:CGFloat,_ source:String) {
        self.x=x; self.y=y; self.right=right; self.bottom=bottom
        self.left=left; self.top=top; self.r=r; self.b=b; self.source=source
    }
}
struct Sheet {
    let width,height:CGFloat
    let parts:[Tile]
    init(_ width:CGFloat,_ height:CGFloat,_ parts:[Tile]) {
        self.width=width; self.height=height; self.parts=parts
    }
}
@MainActor final class TileStore {
    static let shared=TileStore()
    var cache:[String:CGImage]=[:]
    func contains(_ name: String, lab: Bool) -> Bool {
        cache[lab ? "lab"+name:name] != nil
    }
    func read(_ name:String, lab:Bool)->CGImage? {
        let key = lab ? "lab"+name:name
        if let image=cache[key] {return image}
        let tile = (lab ? TextureBank.lab(name):TextureBank.get(name)).parts[0]
        guard let data=Data(base64Encoded:tile.source),
              let src=CGImageSourceCreateWithData(data as CFData,nil),
              let im=CGImageSourceCreateImageAtIndex(src,0,nil) else {return nil}
        cache[key]=im
        return im
    }
}
struct PhotoLayer:View {
    let name:String
    let lab:Bool
    @State private var ready = false
    private var delay: UInt64 {
        if lab { return 0 }
        switch name {
        case "lake", "aqua": return 180_000_000
        case "qing": return 450_000_000
        case "gui": return 650_000_000
        default: return 0
        }
    }
    var body:some View {
        GeometryReader { geo in
            let w=geo.size.width,h=geo.size.height
            if (ready || delay == 0 || TileStore.shared.contains(name, lab: lab)),
               let im=TileStore.shared.read(name, lab:lab) {
                if ["lake","aqua"].contains(name) {
                    Image(decorative:im,scale:1).resizable().scaledToFill().frame(width:w,height:h).clipped()
                } else {
                    Image(decorative:im,scale:1).resizable().frame(width:w,height:h)
                }
            }
        }
        .task(id: name) {
            // Present controls before source decoding on a cold preview.
            guard delay > 0, !TileStore.shared.contains(name, lab: lab) else { return }
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            ready = true
        }
    }
}
struct Raster {
 let w:Int,h:Int,bytes:[UInt8]
 var noise:[Double]=[]
 init(_ width:Int,_ height:Int,_ encoded:String,_ fish:Bool) {
    w=width;h=height;bytes=Array(Data(base64Encoded:encoded)!)
    if fish {
        var seed:UInt32=42
        for _ in 0..<(w*h) {seed=1664525 &* seed &+ 1013904223;noise.append(Double(seed)/4294967296)}
    }
 }
}
struct Bitmap:View {
    let name:String
    var state=HomeState()
    var compact=false
    var body:some View {
        let wave=state.optics && state.wave>0 && state.wave<540 && ["lake","aqua","calm"].contains(name)
        let fish=state.selectedID==name && (state.depth || state.strength>0) && (state.demoTime ?? 0)>560 && (state.demoTime ?? 0)<1210
        ZStack {
            PhotoLayer(name:name,lab:state.lab || compact).id(name)
            if wave || fish {
                Canvas { ctx,size in
                    Warped(r:TextureBank.fx(name),name:name,state:state).draw(&ctx,size)
                }
            }
        }
    }
}
struct Warped {
    let r:Raster
    let name:String
    let state:HomeState
    func draw(_ ctx:inout GraphicsContext,_ size:CGSize) {
        let density = (name=="gui" || name=="qing") ? 1 : 2
        let w=r.w*density,h=r.h*density,b=r.bytes
        let sx=size.width/CGFloat(w),sy=size.height/CGFloat(h)
        let wide=name=="gui"
        let fish=wide || name=="qing"
        let m=GoldMotion((state.demoTime ?? 440)-440)
        let pulse=Pulse(state.wave,camera:state.camera)
        let extent=name=="calm" ? size.height*1864.0/430.0:size.height
        let rad=Double(min(size.width/844,extent/1630))*(name=="aqua" ? 96:99.158)
        let cy=Double(extent)*(name=="aqua" ? 1629.0/1864:707.0/810)-(extent-size.height)
        func pixel(_ x:Int,_ y:Int)->Int {min(h-1,max(0,y))*w+min(w-1,max(0,x))}
        func mask(_ i:Int)->Bool {b[1024+w*h+i]>180}
        func lum(_ i:Int)->Double {
            let k=Int(b[1024+i])*4
            return 0.25*Double(b[k])+0.65*Double(b[k+1])+0.1*Double(b[k+2])
        }
        var paths=[Int:Path]()
        let low = fish ? 0:max(0,Int((cy-2.85*rad)/sy))
        let step = 1
        for y in stride(from:low,to:h,by:step) {
            var last = -1, start=0
            for x in stride(from:0,through:w,by:step) {
                var idx = -1
                if x<w {
                    var i=y*w+x
                    var light=0
                    if fish {
                        let cx=wide ? 264.0:289.0, ay=wide ? 438.0:402.0
                        let px=Double(x)*640/Double(w), py=Double(y)*773/Double(h)
                        var rx=px, ry=py
                        if state.depth {
                            for _ in 0..<3 {
                                let a=(ry-(wide ? 195:80))/(wide ? 536:620)
                                let v=FishProjection(x:rx-cx,y:ry-ay,a:a,wide:wide,directed:true,unit:1,limit:1,m:m)
                                rx+=px-cx-v.x;ry+=py-ay-v.y
                            }
                        }
                        let ix=Int((rx*Double(w)/640).rounded()),iy=Int((ry*Double(h)/773).rounded())
                        let source=pixel(ix,iy)
                        if mask(source) {
                            i=source
                            let k=4*Int(b[1024+i])
                            let red=Double(b[k]),green=Double(b[k+1]),blue=Double(b[k+2])
                            let reject=(red>100 && red-green>27 && green-blue>10 && red-blue>62) || (green>red*1.34 && green>blue*1.25)
                            if !reject && mask(pixel(ix-1,iy)) && mask(pixel(ix+1,iy)) && mask(pixel(ix,iy+1)) && mask(pixel(ix,iy-1)) {
                                let a=ry/773, across=(rx-cx)/(wide ? 345:270)
                                let dx=lum(pixel(ix+1,iy))-lum(pixel(ix-1,iy))
                                let near=(lum(pixel(ix+1,iy))+lum(pixel(ix-1,iy))+lum(pixel(ix,iy+1))+lum(pixel(ix,iy-1)))/4
                                let slope=max(0,lum(i)-lum(pixel(ix+1,iy+1)))
                                let facet=min(1,(slope+1.8*max(0,lum(i)-near))/(wide ? 54:74))
                                let shine=GoldSurface.sample(a:a,b:across,wide:wide,facet:facet,texture:r.noise[i],ridge:min(1,abs(dx)/70),m:m)
                                light=min(10,Int(shine*state.strength*12))
                            }
                        } else if mask(i) {
                            var left=x,right=x
                            while left>0 && mask(pixel(left,y)) {left-=1}
                            while right<w-1 && mask(pixel(right,y)) {right+=1}
                            i=pixel(x-left<right-x ? left:right,y)
                        }
                    } else if Double(y)*sy>cy-2.85*rad {
                        let v=Lens(x:((Double(x)+0.5)*sx-size.width/2)/rad,y:((Double(y)+0.5)*sy-cy)/rad,p:pulse)
                        // Sample the same optical field at subcell centers. Blend
                        // only where displacement or illumination is measurable.
                        let shiftX = v.dx*rad/sx, shiftY = v.dy*rad/sy
                        let coverage = min(4,Int((max(abs(shiftX),abs(shiftY))*2 + abs(v.light)*24).rounded()))
                        if coverage > 0 {
                            let source = pixel(x+Int(shiftX.rounded()), y+Int(shiftY.rounded()))
                            i=(source/w/density)*r.w+(source%w/density)
                            light=Int((v.light*24).rounded())
                            idx=Int(b[1024+i])+256*(light+32)+65536*coverage
                        }
                    }
                    if fish && (mask(y*w+x) || i != y*w+x || light != 0) {
                        idx=Int(b[1024+i])+256*(light+32)
                    }
                }
                if idx != last {
                    if last>=0 {paths[last,default:Path()].addRect(CGRect(x:CGFloat(start)*sx,y:CGFloat(y)*sy,width:CGFloat(x-start)*sx+0.55,height:CGFloat(step)*sy+0.55))}
                    start=x;last=idx
                }
            }
        }
        for key in paths.keys.sorted() {
            let k=key%256*4, gain=Double((key/256)%256-32)/(fish ? 10:24)
            func channel(_ n:Int,_ multiplier:Double)->Double {
                let base=Double(b[k+n])/255
                return min(1,max(0,base+gain*multiplier*(fish ? 1-base:1)))
            }
            ctx.fill(paths[key]!,with:.color(Color(red:channel(0,1),green:channel(1,fish ? 0.64:1),blue:channel(2,fish ? 0.26:1),opacity:fish ? 1:Double(key/65536)/4)))
        }
    }
}
