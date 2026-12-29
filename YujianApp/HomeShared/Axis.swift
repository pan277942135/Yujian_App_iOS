import Foundation

/// Coordinates are in the oriented sampling grid. Unresolved polarity always stays symmetric.
struct FishAxis: Sendable {
    let dx,dy,length,breadth,cx,cy,limit:Double
    let directed:Bool
    init?(_ alpha:[UInt8],w:Int,h:Int) {
        guard w>12,h>12,w<=780,h<=780,w*h==alpha.count else {return nil}
        let pixels=alpha.indices.filter{alpha[$0]>180}
        guard pixels.count>400 else {return nil}
        var xx=0.0,xy=0.0,yy=0.0,x=0.0,y=0.0
        for i in pixels {x+=Double(i%w);y+=Double(i/w)}
        x/=Double(pixels.count);y/=Double(pixels.count)
        var room=Double(max(w,h))
        for i in pixels {
            let u=Double(i%w)-x,v=Double(i/w)-y
            xx+=u*u;yy+=v*v;xy+=u*v
            room=min(room,Double(min(i%w,w-1-i%w,i/w,h-1-i/w)))
        }
        let theta=atan2(2*xy,xx-yy)/2
        let vx=cos(theta),vy=sin(theta)
        let along=pixels.map { Double($0%w)*vx+Double($0/w)*vy }
        let across=pixels.map { Double($0/w)*vx-Double($0%w)*vy }
        let low=along.min()!,high=along.max()!,len=high-low
        let wide=across.max()!-across.min()!
        guard len>40,wide>10 else {return nil}
        var sections=[Double](repeating:0,count:48)
        for a in along {sections[min(47,Int((a-low)*48/len))]+=1}
        guard !sections.contains(0) else {return nil}
        func score(_ s:[Double])->Double {
            var neck=Double.infinity,fan=0.0
            for i in 5...13 {neck=min(neck,(s[i-1]+s[i]+s[i+1])/3)}
            for i in 1...5 {fan=max(fan,(s[i]+s[i+1])/2)}
            return min(fan/neck-1,(s[27...39].sorted()[6]/neck-1)*0.65)
        }
        let first=score(sections),last=score(Array(sections.reversed()))
        directed=len>1.35*wide && max(first,last)>0.23 && abs(first-last)>0.15
        let sign=first>last ? -1.0:1.0
        dx=vx*sign;dy=vy*sign;length=len;breadth=wide;cx=x;cy=y
        limit=min(1,max(0,room/(len*0.22)))
    }
}
