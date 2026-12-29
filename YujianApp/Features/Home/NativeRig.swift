import os
import UIKit
import SwiftUI

/// A v1 contour is in upright, full-photo coordinates. Legacy local rows never
/// acquire an owner from a later login. Only the originating capture can enroll.
struct NativeRig:Sendable {
    let axis:FishAxis
    let alpha:CGImage
    let signature:String
    let columns,rows:[Int]
    init?(_ e:ContourEnvelope,photo:CGImage) {
        let w=e.width,h=e.height,bytes=Array(e.alpha)
        guard abs(Double(photo.width)/Double(photo.height)-Double(w)/Double(h))<0.01,
              let a=FishAxis(bytes,w:w,h:h),
              let provider=CGDataProvider(data:e.alpha as CFData),
              let mask=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:w,
                    space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGBitmapInfo(rawValue:0),
                    provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent) else {return nil}
        axis=a;alpha=mask
        signature=[e.owner,e.record,e.client,e.version,e.attempt,e.generation,e.sourceSHA,e.maskSHA,e.plan].joined(separator:"|")
        var col=[Int](repeating:0,count:w),row=[Int](repeating:0,count:h)
        for i in bytes.indices where bytes[i]>180 {col[i%w]+=1;row[i/w]+=1}
        columns=col;rows=row
    }
    func window(_ size:CGSize)->CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let width = Double(size.width), height = Double(size.height)
        let w = Double(alpha.width), h = Double(alpha.height), ratio = width / height
        let horizontal=w>h*ratio
        let bins=horizontal ? columns:rows
        let cover=horizontal ? h*ratio:w/ratio
        let middle=Double((bins.firstIndex(where:{$0>0}) ?? 0)+(bins.lastIndex(where:{$0>0}) ?? 0)+1)/2
        let p=PhotoPlan(n:bins.count,cover:cover,anchor:middle-(horizontal ? 0:0.12*cover),bins:bins)
        let scale = (horizontal ? width : height) / p.span
        let x = horizontal ? -p.start * scale : (width - w * scale) / 2
        let y = horizontal ? (height - h * scale) / 2 : -p.start * scale
        return CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w * scale), height: CGFloat(h * scale))
    }
}

struct RigFrame:View {
    let rig:NativeRig
    let image:UIImage
    let size:CGSize
    let ticket:Int?
    var body: some View {
        // The crop depends on the contour and layout, never on animation time.
        NativeGoldLayer(rect: rig.window(size), axis: rig.axis, alpha: rig.alpha,
                    image: image, sig: rig.signature+"|\(size)|\(ticket ?? -1)", ticket: ticket)
    }
}

private struct NativeGoldLayer: View {
    let rect: CGRect
    let axis: FishAxis
    let alpha: CGImage
    let image: UIImage
    let sig: String
    let ticket: Int?
    @State private var gate=PresentationGate()
    @State private var tau=770.0
    @State private var last=0.0
    var body:some View {
        let motion=GoldMotion(tau)
        let mask=Image(decorative:alpha,scale:1)
        TimelineView(.animation(paused:tau>=770)) { tick in
            Image(uiImage:image).resizable()
                .frame(width:rect.width,height:rect.height)
                .layerEffect(ShaderLibrary.fishSurface(
                    .image(mask),.float2(Float(rect.width),Float(rect.height)),
                    .float2(Float(alpha.width),Float(alpha.height)),
                    .float4(Float(axis.cx),Float(axis.cy),Float(axis.dx),Float(axis.dy)),
                    .float4(Float(axis.length),Float(axis.breadth),Float(axis.limit),axis.directed ? 1:0),
                    .float4(Float(motion.head),Float(motion.tail),Float(motion.gain),Float(motion.slide))),
                    maxSampleOffset:CGSize(width:180,height:180),isEnabled:tau>120 && tau<770 && ticket != nil)
                .position(x:rect.midX,y:rect.midY)
                .onChange(of:tick.date) { _,_ in
                    let now=ProcessInfo.processInfo.systemUptime*1000
                    guard gate.signature==sig,ticket != nil else {tau=770;return}
                    // Keep elapsed time across sampled boundaries. Protect a skipped phase only on a long frame.
                    let elapsed = max(0, now - last)
                    let target = min(770, tau + elapsed)
                    let sample = GoldFrameClock.sample(tau, interval: elapsed)
                    if sample < target {
                        os_signpost(.event, log: CatchMetrics.log, name: "GoldLongFrame",
                                    "interval_ms=%f extension_ms=%f", elapsed, target - sample)
                    }
                    tau = sample
                    last = now
                }
        }
        .overlay {
            if ticket != nil {
                PresentationWitness(key:sig) { key in
                    guard key==sig,ticket != nil,gate.signature != key else {return}
                    let token=gate.begin(key)
                    let now=ProcessInfo.processInfo.systemUptime*1000
                    gate.visible(key,token,now)
                    if gate.accepts(key,token,now) {last=now;tau=0}
                }.id(sig).allowsHitTesting(false)
            }
        }
        .onChange(of:sig) { _,_ in gate.cancel();tau=770 }
        .onDisappear {gate.cancel();tau=770}
    }
}

/// Sample the presentation tree rather than the destination layout of a
/// SwiftUI transition. Missing evidence fails closed and never runs a timer loop.
struct PresentationWitness: UIViewRepresentable {
    let key: String
    let report: @MainActor @Sendable (String) -> Void

    final class Marker: UIView {
        var report: (@MainActor @Sendable () -> Void)?
        private var link: CADisplayLink?
        private var samples = CenterSamples()
        private var expiry: CFTimeInterval = 0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { stop(); return }
            guard link == nil, report != nil else { return }
            expiry = CACurrentMediaTime() + 1.5
            let clock = CADisplayLink(target: self, selector: #selector(sample))
            clock.add(to: .main, forMode: .common)
            link = clock
        }

        func stop() {
            link?.invalidate()
            link = nil
            report = nil
        }

        @objc private func sample() {
            guard let window, window.windowScene?.activationState == .foregroundActive,
                  CACurrentMediaTime() < expiry else { stop(); return }
            guard let current = layer.presentation(), let root = window.layer.presentation(),
                  !current.bounds.isEmpty, !current.isHidden, current.opacity > 0 else {
                _ = samples.observe(nil)
                return
            }
            let rect = current.convert(current.bounds, to: root)
            guard samples.observe(root.bounds.intersects(rect) ? Double(rect.midX-root.bounds.midX) : nil)
            else { return }
            let callback = report
            stop()
            os_signpost(.event, log: CatchMetrics.log, name: "CenteredPhoto")
            callback?()
        }
    }

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isOpaque = false
        marker.report = { report(key) }
        return marker
    }
    func updateUIView(_ uiView: Marker, context: Context) {}
    static func dismantleUIView(_ uiView: Marker, coordinator: ()) { uiView.stop() }
}
