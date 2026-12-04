import CoreGraphics

// The same smooth profile and deposition rule are used on window ledges and on the Dock.
enum SnowProfile {
    static let shadow=CGColor(red:0.025,green:0.10,blue:0.20,alpha:0.28)
    static let frost=CGColor(red:0.86,green:0.94,blue:1,alpha:0.98)
    static let highlight=CGColor(gray:1,alpha:0.93)
    static func shape(_ depths:[CGFloat], at rect:CGRect, lift:CGFloat=0,taperEdges:Bool=true) -> CGPath {
        let p=CGMutablePath()
        guard depths.count>1 else { return p }
        let bottom=rect.minY-1+lift
        p.move(to:CGPoint(x:rect.minX,y:bottom))
        let tops=depths.enumerated().map { i,d in
            let taper=taperEdges ? min(1,CGFloat(min(i,depths.count-1-i)+1)/4) : 1
            return CGPoint(x:rect.minX+rect.width*CGFloat(i)/CGFloat(depths.count-1),y:rect.minY+lift+d*taper)
        }
        p.addLine(to:tops[0])
        for i in 1..<tops.count {
            let a=tops[i-1],b=tops[i]
            p.addQuadCurve(to:CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2),control:a)
        }
        p.addQuadCurve(to:tops[tops.count-1],control:tops[tops.count-1])
        p.addLine(to:CGPoint(x:rect.maxX,y:bottom))
        p.closeSubpath()
        return p
    }

    static func deposit(_ amount:CGFloat,into depths:inout [CGFloat],bin:Int,cap:CGFloat=12) {
        guard depths.indices.contains(bin) else { return }
        depths[bin]=min(cap,depths[bin]+amount)
        for neighbor in [bin-1,bin+1] where depths.indices.contains(neighbor) {
            depths[neighbor]=min(cap,depths[neighbor]+amount*0.41)
        }
    }
}
