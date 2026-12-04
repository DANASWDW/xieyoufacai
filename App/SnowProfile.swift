import CoreGraphics

enum WinterMotion {
    static let vehicleSpeed:CGFloat=68
    static func duration(distance:CGFloat, minimum:CGFloat=0) -> CGFloat {
        max(minimum,distance/vehicleSpeed)
    }
}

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

    static func lowerAtCorner(_ x:CGFloat,width:CGFloat,radius:CGFloat)->CGFloat {
        let edge=max(0,min(radius,min(x,width-x)))
        let axis=radius-edge
        return radius-sqrt(max(0,radius*radius-axis*axis))
    }

    static func wrapped(_ depths:[CGFloat], at rect:CGRect, radius:CGFloat=16, overlap:CGFloat=9, lift:CGFloat=0)->CGPath {
        let p=CGMutablePath()
        guard depths.count>1,rect.width>radius*2 else { return p }
        let steps=(0..<depths.count).map{ rect.width*CGFloat($0)/CGFloat(depths.count-1) }
        let corners=(0...16).flatMap{ i -> [CGFloat] in
            let x=radius*CGFloat(i)/16
            return [x,rect.width-x]
        }
        let xs=Set(steps+corners).sorted()
        func base(_ x:CGFloat)->CGFloat { rect.minY-lowerAtCorner(x,width:rect.width,radius:radius)+lift }
        func height(_ x:CGFloat)->CGFloat {
            let i=x/rect.width*CGFloat(depths.count-1)
            let a=min(depths.count-1,Int(i)), b=min(depths.count-1,a+1)
            return max(1.15,depths[a]+(depths[b]-depths[a])*(i-CGFloat(a)))
        }
        p.move(to:CGPoint(x:rect.minX,y:base(0)-overlap))
        let top=xs.map{CGPoint(x:rect.minX+$0,y:base($0)+height($0))}
        p.addLine(to:top[0])
        for i in 1..<top.count {
            let a=top[i-1],b=top[i]
            p.addQuadCurve(to:CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2),control:a)
        }
        p.addLine(to:top[top.count-1])
        for x in xs.reversed() {
            p.addLine(to:CGPoint(x:rect.minX+x,y:base(x)-overlap))
        }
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
