import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
#if DEBUG
precondition(RecognitionAdmission.isEnabled)
#else
precondition(!RecognitionAdmission.isEnabled)
#endif
print("candidate admission", RecognitionAdmission.isEnabled)
var gold = "tau,t,head,tail,gain,slide\n"
for i in 0...770 {
    let g = GoldMotion(Double(i))
    gold += "\(i),\(i+440),\(g.head),\(g.tail),\(g.gain),\(g.slide)\n"
}
var shutter = "t,scene,scale,r1,a1,r2,a2\n"
for i in 0...540 {
    for camera in [false, true] {
        let w = Pulse(Double(i), camera: camera)
        let scene = camera ? "camera" : "home"
        shutter += "\(i),\(scene),\(w.scale),\(w.r1),\(w.a1),\(w.r2),\(w.a2)\n"
    }
}
try gold.write(to: output.appendingPathComponent("gold.csv"), atomically: true, encoding: .utf8)
try shutter.write(to: output.appendingPathComponent("shutter.csv"), atomically: true, encoding: .utf8)
for width in 799...801 {
    let p = PhotoPlan(n: 1000, cover: Double(width), anchor: 500, bins: Array(repeating: 1, count: 1000))
    precondition(p.full == (width >= 800))
    print("projection", width, p.full)
}
var gate = PresentationGate()
let a = gate.begin("A")
gate.visible("A", a, 0)
for t in 119...121 {
    precondition(gate.accepts("A", a, Double(t)) == (t <= 120))
    print("gate", t, gate.accepts("A", a, Double(t)))
}
let b = gate.begin("B")
gate.visible("A", a, 121)
precondition(!gate.accepts("B", b, 121))
let a2 = gate.begin("A")
gate.visible("A", a2, 140)
precondition(!gate.accepts("A", a, 140) && gate.accepts("A", a2, 140))
gate.cancel()
precondition(!gate.accepts("A", a2, 140))
print("A B A cancellation ok")
for rates in [[30], [60], [120], [30, 120, 60]] {
    var wall = 0.0, tau = 0.0, legacy = 0.0
    var index = 0
    while tau < 770 {
        let dt = 1000.0 / Double(rates[index % rates.count])
        tau = GoldFrameClock.sample(tau, interval: dt)
        wall += dt
        precondition(abs(min(770, wall) - tau) < 0.0001)
        index += 1
    }
    var ticks = 0
    while legacy < 770 {
        legacy = GoldMotion.next(legacy, 1000.0 / Double(rates[ticks % rates.count]))
        ticks += 1
    }
    print("synthetic Hz", rates, "prior ticks", ticks, "new ticks", index, "wall ms", wall)
}
precondition(GoldFrameClock.sample(110, interval: 300) == 120)
precondition(GoldFrameClock.sample(400, interval: 300) == 418)
print("long-frame boundaries ok")

func testPublication() throws {
    let fm = FileManager.default
    let root = output.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let url = root.appendingPathComponent("intent.image")
    let bytes = Data([1, 2, 3])
    func validate(_ file: URL) throws {
        guard try Data(contentsOf: file) == bytes else { throw CocoaError(.fileReadCorruptFile) }
    }
    do {
        try ExclusivePhoto.publish(Data(), to: url, verify: validate)
        fatalError("accepted empty bytes")
    } catch { precondition(!fm.fileExists(atPath: url.path)) }
    try ExclusivePhoto.publish(bytes, to: url, verify: validate)
    // Simulate loss of the response after publication and retry with the same ID.
    try ExclusivePhoto.publish(bytes, to: url, verify: validate)
    do {
        try ExclusivePhoto.publish(Data([4]), to: url) { file in
            guard try Data(contentsOf: file) == Data([4]) else { throw CocoaError(.fileReadCorruptFile) }
        }
        fatalError("replaced file")
    } catch { try validate(url) }
    let competing = root.appendingPathComponent("race.image")
    do {
        try ExclusivePhoto.publish(bytes, to: competing) { _ in
            try Data([4]).write(to: competing, options: .withoutOverwriting)
        }
        fatalError("replaced concurrent writer")
    } catch {
        let actual = try Data(contentsOf: competing)
        precondition(actual == Data([4]))
    }
    let entries = try fm.contentsOfDirectory(atPath: root.path)
    precondition(entries.count == 2)
    print("exclusive publication: empty rejected, retry, conflict, competing writer, cleanup ok")
}
try testPublication()

func submission(_ name: String, _ digest: String?, manual: Bool = false) -> CatchSubmission {
    CatchSubmission(clientRecordID: "A", speciesKey: name, speciesName: name, confidence: 0.7,
                    modelVersion: "fixture", predictedSpeciesKey: "test", predictedSpeciesName: "test",
                    predictedConfidence: 0.7, predictedClassIndex: 1, capturedAt: Date(timeIntervalSince1970: 0),
                    lengthCentimeters: nil, weightKilograms: nil, location: nil, story: nil,
                    imageFileName: digest == nil ? nil : "A.image", imageSHA256: digest,
                    entrySource: manual ? "manual" : "recognition_candidate")
}
let corrected = submission("corrected", "photo1")
precondition(corrected.sameAttempt(as: corrected))
precondition(!submission("initial", "photo1").sameAttempt(as: corrected))
precondition(!submission("corrected", "photo2").sameAttempt(as: corrected))
precondition(!submission("initial", "photo2").sameAttempt(as: corrected))
let manual = submission("first", nil, manual: true)
precondition(manual.sameAttempt(as: manual))
precondition(!submission("other", nil, manual: true).sameAttempt(as: manual))
print("same-attempt correction, mismatched photo, manual no-photo retry and conflict ok")

// Force reselection at every suspension between library read and inference.
// No sleeps or timing assumptions. A stale defer must not release the new selection.
@MainActor
func checkSelection(_ phase: String, exit: Bool) async {
    var selection = PhotoSelection()
    let first = selection.begin()
    let phases = ["library", "preparation", "pickerDiagnostic", "readyDiagnostic", "memoryDiagnostic"]
    var resumed: UUID?
    for step in phases {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            if step == phase {
                resumed = selection.begin()
                if exit { selection.invalidate() }
            }
            continuation.resume()
        }
        if !selection.owns(first) {
            precondition(step == phase)
            break
        }
        precondition(resumed == nil)
    }
    guard let resumed else { fatalError("missed controlled reselection") }
    precondition(!selection.owns(first))
    selection.finish(first)
    precondition(selection.owns(resumed) == !exit)
    selection.finish(resumed)
    precondition(!selection.owns(resumed))
    print("selection", phase, exit ? "A -> B -> exit, no owner" : "A -> B, only B owns")
}
for phase in ["library", "preparation", "pickerDiagnostic", "readyDiagnostic", "memoryDiagnostic"] {
    await checkSelection(phase, exit: false)
    await checkSelection(phase, exit: true)
}

let rowIDs = (0..<1000).map { "local:\($0)" } + ["local:0"]
let rowIndex = HomeRowIndex(ids: rowIDs, digests: rowIDs.map { _ in nil })
precondition(HomeRowIndex(ids: [], digests: []).photoOffset("photo:x") == nil)
precondition(rowIndex["local:0"] == 0 && rowIndex["local:999"] == 999)
precondition(rowIndex.photoOffset("lake") == nil && rowIndex.photoOffset("photo:gone") == nil)
for n in 0..<1000 {
    precondition(rowIndex.photoOffset("photo:" + rowIDs[n]) == n)
}
print("home index: empty, 1000 rows, duplicate, missing and non-photo keys ok")

let date = Date(timeIntervalSince1970: 0)
let nearMidnight = Date(timeIntervalSince1970: 16*3600)
let entries = [
    HomeEntry(id:"z",server:"a",capturedAt:date,speciesID:nil,speciesKey:"old"),
    HomeEntry(id:"a",server:nil,capturedAt:date,speciesID:nil,speciesKey:"fish"),
    HomeEntry(id:"b",server:"a",capturedAt:nearMidnight,speciesID:"fish",speciesKey:"other"),
    HomeEntry(id:"c",server:nil,capturedAt:date,speciesID:nil,speciesKey:"second")
]
let archive = HomeArchive(entries.reversed())
precondition(archive.index.ids == ["b","a","c"] && archive.species == 2 && archive.days == 2)
precondition(HomeArchive(entries + entries).index.ids == archive.index.ids)
precondition(HomeArchive([]).index.ids.isEmpty)
print("Shanghai day, server/client namespaces, duplicates and ties ok")
var stencil=[UInt8](repeating:0,count:160*100)
for y in 30..<60 { for x in 20..<140 { stencil[y*160+x]=255 } }
func check(_ bytes:[UInt8], _ error:ContourQuality.Rejection?, x:Range<Int> = 20..<140) {
    do {try ContourQuality.validate(bytes,width:160,height:100,x:x,y:30..<60);precondition(error==nil)}
    catch let failure as ContourQuality.Rejection {precondition(failure==error)}
    catch {fatalError()}
    print(error?.rawValue ?? "connected")
}
check(stencil,nil);check(stencil,.association,x:0..<12);check([],.dimensions)
var cut=stencil;cut[0]=255;check(cut,.clipped)
cut=stencil;cut[25*160+100]=255;check(cut,.fragmented)
check([UInt8](repeating:0,count:16000),.empty)

var centers = CenterSamples()
for x: Double? in [120, 4, 0.9, 0, nil, 0, 0, 2, 0.10, 0.05] {
    precondition(!centers.observe(x))
}
precondition(centers.observe(0))
precondition(!centers.observe(0))
print("presentation center: moving, lost layer, rebound and one stable callback ok")

do {
    let file = output.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    func key(_ pixels: Int = 512) -> String? {
        PhotoVersion.key(file, digest: String(repeating: "a", count: 64), pixels: pixels)
    }
    precondition(key() == nil)
    try Data([1,2,3]).write(to: file)
    let first = key()
    precondition(first != nil && first == key() && first != key(256))
    try Data([2,1,3]).write(to: file, options: .atomic)
    precondition(first != key())
    try FileManager.default.removeItem(at: file)
    precondition(key() == nil)
    print("photo version: stable, pixel size, same-length replacement and deletion ok")
}
