import SwiftUI

enum HomeAction {
    case interrupt
    case select(String), detail(String), guide, archive, days, profile, camera, album, retry, back
}
struct HomeRecord: Identifiable {
    let id, name, date, media: String
    var weight: String? = nil
    var length: String? = nil
}
enum ArchivePhase { case loading, ready, failed }
struct HomeState {
    var load:ArchivePhase = .ready
    var records:[HomeRecord] = []
    var selectedID:String = ""
    var species = 0
    var days = 0
    var camera = false
    var wave = 540.0
    var demoTime: Double? = nil
    var strength = 1.0
    var depth = true
    var optics = true
    var reduce = false
    var fontScale=1.0
    var lab=false
    var deferDrag=false

    var selectedOffset = 0
    var selected:Int { records.indices.contains(selectedOffset) ? selectedOffset : 0 }
}
struct HomeLayout {
    let width,height,unit,card,center,shutter:CGFloat
    init(_ size:CGSize) {
        width = min(size.width,560)
        height = size.height
        unit = min(width/844,height/1630)
        card = min(width/844,height/1864)
        center = height*935/1864
        shutter = height*1629/1864
    }
    var section:CGFloat { min(height*440/1864,center-437*card-26) }
    // Keep the lens at its optical anchor. Compact controls retain a 44 pt target.
    static let minimumHeight: CGFloat = 667
    var statisticsY: CGFloat { min(height*302/1864, section-49) }
    var albumY: CGFloat {
        let edge = height*707/810 + max(26, unit*99.1585)
        return min(height-22, max(edge+23, min(height-26, height*1788/1864)))
    }
    var captionY: CGFloat {
        let edge = shutter + max(26, unit*96)
        return min(height-22, max(edge+23, min(height-25, height*1770/1864)))
    }
    var allButton: CGRect {
        CGRect(x: width/2 + width*370/844 - 64, y: section-24, width: 64, height: 48)
    }
    // Align the interactive surface with the face, not its 18-unit shadow margin.
    var deck: CGRect {
        CGRect(x: 0, y: center - 437*card, width: width, height: 874*card)
    }
    var neighborWidth: CGFloat { max(44, min(48, (width-636*card)/2)) }
    func pageDelta(dx: CGFloat, dy: CGFloat, amount: Double, fast: Bool, lab: Bool) -> Int {
        guard abs(dx) > abs(dy), fast || abs(amount) > (lab ? 0.5 : 0.30) else { return 0 }
        return amount > 0 ? 1 : -1
    }
    static let ink = Color(red:0.035,green:0.227,blue:0.267)
}
typealias HomeMedia = (String,HomeState)->AnyView
