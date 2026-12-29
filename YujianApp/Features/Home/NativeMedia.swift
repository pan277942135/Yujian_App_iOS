import SwiftUI
import UIKit
import CryptoKit
import ImageIO

private struct OriginalAsset: View {
    let key: String
    @State private var decoded: CGImage?
    var body: some View {
        Group {
            if let decoded {
                Image(decorative: decoded, scale: 1).resizable().interpolation(.high)
            } else {
                Color.clear
            }
        }.task(id: key) {
            let next = await HomeImageCache.shared.asset(key)
            if !Task.isCancelled { decoded = next }
        }
    }
}

struct NativeWater: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    let key:String
    let state:HomeState
    var body:some View {
        if ["lake","aqua","calm"].contains(key) {
            GeometryReader { geo in
                let w=geo.size.width,h=geo.size.height
                let lens=Pulse(state.wave,camera:state.camera)
                let r=Float(min(min(w,560)/844,h/1630))*(key=="aqua" ? 96:99.158)
                let y=Float(h)*(key=="aqua" ? 1629.0/1864:707.0/810)
                // Each crest displaces at most 0.168 radius at unit gain.
                // Add a point for the interpolation footprint.
                let margin = ceil(CGFloat(r) * 0.168 * CGFloat(abs(lens.a1)+abs(lens.a2))) + 1
                let bubbles = key=="aqua" && !reduced && !lowPower && !hot
                let source = bubbles ? "clean":key
                OriginalAsset(key:source).id(source).scaledToFill().frame(width:w,height:h).clipped()
                    .overlay { if key == "lake" || bubbles { Ambience(lake:key=="lake",economy:lowPower || hot) } }
                    .layerEffect(ShaderLibrary.waterLens(.float2(Float(w),Float(h)), .float2(Float(w/2),y),.float(r),
                        .float4(Float(lens.r1),Float(lens.a1),Float(lens.r2),Float(lens.a2))),
                        maxSampleOffset:CGSize(width:margin,height:margin),isEnabled:r>0 && (lens.a1>0 || lens.a2>0) && state.wave>0 && state.wave<540 && !state.reduce && state.optics)
            }.onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
                hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
            }.onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        } else {
            OriginalAsset(key:key).id(key)
        }
    }
}

struct ContourEnvelope:Codable,Sendable {
    let schema:Int
    let owner,record,client,version,attempt,generation,sourceSHA,maskSHA,plan:String
    let width,height:Int
    let alpha:Data
    let accepted,ambiguous:Bool
    func valid(for id:String,sha:String,signature:MediaIdentity)->Bool {
        guard schema==1,accepted,!ambiguous,client==id,sourceSHA==sha,record==signature.record,
              owner==signature.owner,version==signature.version,attempt==signature.attempt,
              generation==signature.generation,plan==signature.plan,maskSHA==signature.maskSHA,
              ![record,owner,attempt,generation,version,plan].contains(""),
              width>12,height>12,width<=780,height<=780,alpha.count==width*height,
              alpha.lazy.filter({$0>180}).prefix(401).count>400 else {return false}
        return digest(alpha)==maskSHA
    }
}
struct MediaIdentity:Codable,Sendable {
    let owner,record,version,attempt,generation,plan,maskSHA:String
}
private func digest(_ data:Data)->String {
    SHA256.hash(data:data).map {String(format:"%02x",$0)}.joined()
}

struct NativePhoto:View {
    let record:SavedFishCatch
    var ticket:Int?
    @State private var rig:NativeRig?
    @State private var image:UIImage?
    @Environment(\.displayScale) private var scale
    @State private var retry=0
    @State private var loadedKey=""
    @State private var failed=false
    var body:some View {
        let file=record.imageFileName, sha=record.imageSHA256, client=record.clientRecordID
        GeometryReader { g in
            let target = max(1280,Int(ceil(max(g.size.width,g.size.height)*scale/64))*64)
            let key=[String(target),client,file ?? "",sha ?? "",String(retry)].joined(separator:"|")
            Group {
                let w=g.size.width,h=g.size.height
                if loadedKey==key,let image {
                    ZStack {
                        if rig?.window(g.size).contains(CGRect(origin:.zero,size:g.size)) != true {
                            Image(uiImage:image).resizable().scaledToFill()
                                .frame(width:w,height:h).clipped().blur(radius:18)
                        }
                        if let rig {
                            RigFrame(rig:rig,image:image,size:g.size,ticket:ticket)
                        } else {
                            Image(uiImage:image).resizable().scaledToFit().frame(width:w,height:h)
                        }
                    }.clipped()
                } else {
                    VStack {
                        Image(systemName:"fish").font(.largeTitle)
                        if file == nil {Text("未添加照片")}
                        else if failed {Button("重新读取"){retry+=1}}
                        else { ProgressView() }
                    }.frame(width:w,height:h).background(AppPalette.lakeWhite)
                }
            }.task(id:key) {
                failed=false;image=nil
                guard let url=CatchPhotoStorage.fileURL(for:file) else {failed=true;return}
                rig=nil
                let job=Task.detached(priority:.userInitiated) { () -> (CGImage,NativeRig?)? in
                    guard let data=try? Data(contentsOf:url,options:.mappedIfSafe),!data.isEmpty,
                          !Task.isCancelled else {return nil}
                    let actual=digest(data)
                    guard sha==nil || sha==actual else {return nil}
                    guard let photo=await HomeImageCache.shared.photo(data,digest:actual,target:target) else {return nil}
                    // A trusted independent manifest is required. Current R1.1 records have none.
                    guard let sha,sha==actual,!Task.isCancelled,
                          let proof=try? Data(contentsOf:url.appendingPathExtension("identity-v1")),
                          let signature=try? JSONDecoder().decode(MediaIdentity.self,from:proof),
                          signature.owner=="local-device",signature.record==client,
                          let metadata=try? Data(contentsOf:url.appendingPathExtension("contour-v1")),
                          let contour=try? JSONDecoder().decode(ContourEnvelope.self,from:metadata),
                          contour.valid(for:client,sha:actual,signature:signature) else {return (photo,nil)}
                    return (photo,NativeRig(contour,photo:photo))
                }
                let decoded=await withTaskCancellationHandler(operation:{await job.value},onCancel:{job.cancel()})
                guard !Task.isCancelled else {return}
                loadedKey=key
                if let decoded {image=UIImage(cgImage:decoded.0);rig=decoded.1} else {failed=true}
            }
        }
    }
}

// Call only from the same accepted local capture transaction. No registration
// is attempted for recognition candidates without a separately verified mask.
enum LocalContourStore {
    static func enroll(_ envelope:ContourEnvelope,expected:MediaIdentity,client:String,file:String,sha:String) throws {
        guard expected.owner=="local-device",expected.record==client,file==client+".image",
              envelope.valid(for:client,sha:sha,signature:expected),
              let url=CatchPhotoStorage.fileURL(for:file),digest(try Data(contentsOf:url))==sha else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let encoder=JSONEncoder()
        try encoder.encode(envelope).write(to:url.appendingPathExtension("contour-v1"),options:.atomic)
        try encoder.encode(expected).write(to:url.appendingPathExtension("identity-v1"),options:.atomic)
    }
}
