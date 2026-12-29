import Foundation

struct PhotoPlan {
    let start,span:Double
    let full:Bool
    // Histogram is measured along the crop axis after orientation correction.
    init(n:Int,cover:Double,anchor:Double,bins:[Int]?,box:Range<Int>? = nil) {
        let origin = anchor-cover/2
        if let bins,bins.count==n,bins.reduce(0,+)>0 {
            var prefix=[0]
            for b in bins {prefix.append(prefix.last!+b)}
            let total=prefix[n]
            var length=n, left=0
            for right in 1...n {
                while left<right && 5*(prefix[right]-prefix[left])>=4*total {
                    length=min(length,right-left)
                    left+=1
                }
            }
            let size=min(n,max(Int(cover.rounded(.up)),length))
            var best=0, score = -1
            for i in 0...(n-size) {
                let count=prefix[i+size]-prefix[i]
                if count>score || (count==score && abs(Double(i)-origin)<abs(Double(best)-origin)) {
                    score=count; best=i
                }
            }
            span=Double(size); start=Double(best); full=Double(length)<=cover && score*5>=4*total
        } else if let box, !box.isEmpty,box.lowerBound>=0,box.upperBound<=n {
            let needed=Double(box.count)*0.8
            span=max(cover,needed)
            let low=max(0,Double(box.lowerBound)+needed-span)
            let high=min(Double(n)-span,Double(box.upperBound)-needed)
            start=max(low,min(high,anchor-span/2)); full=needed<=cover
        } else {
            start=0; span=Double(n); full=false
        }
    }
}

struct PresentationGate {
    private(set) var serial=0
    private(set) var signature=""
    private(set) var rendered:Double?
    mutating func cancel() {serial+=1; rendered=nil; signature=""}
    mutating func begin(_ key:String) -> Int {cancel(); signature=key; return serial}
    mutating func visible(_ key:String,_ token:Int,_ ms:Double) {
        if key==signature && token==serial && rendered==nil {rendered=ms}
    }
    func accepts(_ key:String,_ token:Int,_ ms:Double) -> Bool {
        guard let rendered,!key.isEmpty,token==serial,key==signature else {return false}
        return ms>=rendered && ms-rendered<=120
    }
}
