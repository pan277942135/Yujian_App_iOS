import SwiftUI
import UIKit
import SwiftData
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

extension ContourEnvelope {
    // Legacy v1 sidecars alone cannot establish an independent current revision.
    static func authorized(_ bytes: Data, revision: String, binding: String, id: String, sha: String) -> Self? {
        guard bytes.count < 1_000_000, digest(bytes) == revision,
              let e = try? PropertyListDecoder().decode(Self.self, from: bytes),
              e.attempt == id, e.version == FishContourCandidate.source,
              e.valid(for: id, sha: sha, signature: MediaIdentity(owner: "local-device", record: id,
                  version: FishContourCandidate.source, attempt: id, generation: binding,
                  plan: e.plan, maskSHA: e.maskSHA)) else { return nil }
        return e
    }
}

struct NativePhoto:View {
    @Environment(\.modelContext) private var context
    @State private var turnGate = PresentationGate()
    @State private var suppressedTicket: Int?
    @State private var rigKey = ""
    let record:HomeEntry
    var ticket:Int?
    @State private var rig:NativeRig?
    @State private var image:UIImage?
    @Environment(\.displayScale) private var scale
    @State private var retry=0
    @State private var loadedKey=""
    @State private var failed=false
    var body:some View {
        let file=record.imageFileName, sha=record.imageSHA256, client=record.id
        GeometryReader { g in
            let target = max(1280,Int(ceil(max(g.size.width,g.size.height)*scale/64))*64)
            let key=[String(target),client,file ?? "",sha ?? "",String(retry)].joined(separator:"|")
            let revision = record.contourRevision ?? ""
            let registration = key + "|" + revision
            let turn = key + "|\(g.size)|\(ticket ?? -1)"
            let rig = rigKey == registration ? self.rig : nil
            Group {
                let w=g.size.width,h=g.size.height
                if loadedKey==key,let image {
                    ZStack {
                        if rig?.window(g.size).contains(CGRect(origin:.zero,size:g.size)) != true {
                            Image(uiImage:image).resizable().scaledToFill()
                                .frame(width:w,height:h).clipped().blur(radius:18)
                        }
                        if let rig {
                            RigFrame(rig:rig,image:image,size:g.size,ticket:ticket == suppressedTicket ? nil : ticket)
                        } else {
                            Image(uiImage:image).resizable().scaledToFit().frame(width:w,height:h)
                        }
                    }.clipped().overlay {
                        if rig == nil, ticket != nil {
                            PresentationWitness(key: turn) { id in
                                guard id == turn, turnGate.signature != id else { return }
                                let token = turnGate.begin(id)
                                turnGate.visible(id, token, ProcessInfo.processInfo.systemUptime * 1000)
                            }.id(turn).allowsHitTesting(false)
                        }
                    }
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
                guard file != nil else {failed=true;return}
                self.rig=nil
                let decoded = await HomeImageCache.shared.displayPhoto(file: file, data: nil, digest: sha, pixels: target)
                guard !Task.isCancelled else {return}
                loadedKey=key
                if let decoded {image=UIImage(cgImage:decoded)} else {failed=true}
            }
            .task(id: registration + (loadedKey == key && image != nil ? "|ready" : "|waiting")) {
                guard loadedKey == key, let photo = image?.cgImage, let sha, !revision.isEmpty else {return}
                let container = context.container
                guard let envelope = try? await CatchWriter.shared.loadContour(id: client, sha: sha,
                    revision: revision, in: container), !Task.isCancelled else {return}
                let prepared = await Task.detached(priority: .utility) { NativeRig(envelope, photo: photo) }.value
                guard !Task.isCancelled, loadedKey == key else {return}
                // If the original was already centered, only accept a new crop
                // within the same 120 ms window. The new rig needs its own witness.
                let now = ProcessInfo.processInfo.systemUptime * 1000
                let missed = turnGate.signature == turn && !turnGate.accepts(turn, turnGate.serial, now)
                suppressedTicket = missed ? ticket : nil
                self.rig = prepared
                rigKey = registration
            }
        }
    }
}
