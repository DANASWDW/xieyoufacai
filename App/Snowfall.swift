import AppKit
import QuartzCore

// Layer-backed sprites keep the animation independent of the content behind it.
final class SnowfallView: NSView {
    private struct Grain {
        let layer: CALayer
        var x: CGFloat
        var y: CGFloat
        let speed: CGFloat
        let phase: CGFloat
        let sway: CGFloat
        let spin: CGFloat
        let opacity: Float
    }

    private var grains: [Grain] = []
    private var previous: Double?
    private var elapsed: CGFloat = 0
    private var appliedDensity = 0
    private(set) var frost: FrostScene?
    private let occlusionMask=CAShapeLayer()
    private var lastOcclusion: [CGRect]?
    private var lastBounds=CGRect.null
    var userWind: CGFloat=0
    // The grains traverse the physical top of the display. The menu-bar body
    // hides them until they emerge below it; the slim top overlay shows births.
    var hiddenTopInset:CGFloat=0
    override var isOpaque: Bool { false }

    override init(frame: NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        layer?.masksToBounds=true
    }
    required init?(coder: NSCoder) { super.init(coder:coder) }

    private static let sprites = (0...2).map { style -> CGImage? in
        let n = 48
        guard let ctx=CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let center=CGPoint(x:24,y:24)
        ctx.setShadow(offset:CGSize(width:0,height:-1),blur:3.0,color:CGColor(gray:0.05,alpha:0.54))
        if style != 2 {
            let inset:CGFloat=style == 0 ? 13 : 10
            ctx.setFillColor(CGColor(gray:1,alpha:1))
            ctx.fillEllipse(in:CGRect(x:inset,y:inset,width:48-inset*2,height:48-inset*2))
        } else {
            ctx.setStrokeColor(CGColor(red:0.94,green:0.98,blue:1,alpha:1))
            ctx.setLineWidth(3.45)
            ctx.setLineCap(.round)
            for i in 0..<6 {
                let a=Double(i)*Double.pi/3
                func p(_ r:CGFloat,_ angle:Double) -> CGPoint { CGPoint(x:center.x+r*cos(angle),y:center.y+r*sin(angle)) }
                ctx.move(to:center);ctx.addLine(to:p(19,a))
                for sign in [-1.0,1.0] {
                    ctx.move(to:p(9.5,a));ctx.addLine(to:p(16.5,a+sign*0.40))
                }
            }
            ctx.strokePath()
            ctx.setShadow(offset:.zero,blur:0,color:nil)
            ctx.setFillColor(CGColor(gray:1,alpha:1))
            ctx.fillEllipse(in:CGRect(x:20,y:20,width:8,height:8))
        }
        return ctx.makeImage()
    }

    func setFrost(_ enabled: Bool) {
        if enabled {
            if frost == nil, let layer { frost=FrostScene(parent:layer) }
        } else {
            frost?.remove()
            frost=nil
        }
    }

    // Use the desktop z-order first. This mask also keeps the snow from
    // showing through translucent window materials and rounded panel corners.
    func protectWindows(_ windows:[CGRect], frame:CGRect) {
        guard lastOcclusion != windows || lastBounds != frame else { return }
        lastOcclusion=windows;lastBounds=frame
        CATransaction.begin();CATransaction.setDisableActions(true)
        var covers=windows
        if hiddenTopInset>0 {
            covers.append(CGRect(x:frame.minX,y:frame.maxY-hiddenTopInset,width:frame.width,height:hiddenTopInset))
        }
        if let exposed=WindowLedges.airborneMask(size:frame.size,origin:frame.origin,appWindows:covers) {
            occlusionMask.frame=bounds
            occlusionMask.fillColor=CGColor(gray:0,alpha:1)
            occlusionMask.path=exposed
            layer?.mask=occlusionMask
        } else { layer?.mask=nil }
        CATransaction.commit()
    }

    func snowRegionContains(_ point: CGPoint) -> Bool {
        bounds.contains(point) && (layer?.mask == nil || (occlusionMask.path?.contains(point) ?? false))
    }

    func clearFallingParticles() {
        guard !grains.isEmpty else { return }
        CATransaction.begin();CATransaction.setDisableActions(true)
        for grain in grains { grain.layer.removeFromSuperlayer() }
        grains.removeAll()
        appliedDensity=0;previous=nil
        CATransaction.commit()
    }

    func advance(at time: Double, density: Int, depositOn ledges: FrostScene?=nil) {
        guard let root=layer, bounds.width > 20, bounds.height > 20 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if density != appliedDensity {
            let target=max(1,Int(min(730,max(12,bounds.width*bounds.height/4700))*CGFloat(density)/100))
            // New and recycled grains enter above the physical top edge.
            let existing=grains.count
            while grains.count < target {
                let roll=Int.random(in:0..<100)
                let kind=grains.count < 3 ? grains.count : (roll < 35 ? 0 : (roll < 65 ? 1 : 2))
                let speed:CGFloat = kind == 0 ? .random(in:26...52) : (kind == 1 ? .random(in:44...86) : .random(in:65...110))
                let size:CGFloat = kind == 0 ? .random(in:3.0...5.5) : (kind == 1 ? .random(in:6.5...11.0) : .random(in:15.0...27.0))
                let opacity: Float = kind == 0 ? .random(in:0.28...0.59) : (kind == 1 ? .random(in:0.59...0.90) : .random(in:0.79...0.98))
                let sprite=CALayer()
                sprite.bounds=CGRect(x:0,y:0,width:size,height:size)
                sprite.contents=Self.sprites[kind]
                sprite.contentsGravity = .resizeAspect
                sprite.contentsScale=2
                let phase=CGFloat.random(in:0...6.28)
                let fraction=(CGFloat(grains.count-existing)+CGFloat.random(in:0..<1))/CGFloat(max(1,target-existing))
                let y=bounds.height+size*0.35+fraction*106
                let x=CGFloat.random(in:0...bounds.width)
                sprite.position=CGPoint(x:x,y:y)
                root.addSublayer(sprite)
                grains.append(Grain(layer:sprite,x:x,y:y,speed:speed,phase:phase,
                                    sway:.random(in:4...25),spin:kind == 2 ? .random(in:-0.64...0.64) : 0,opacity:opacity))
            }
            if grains.count > target {
                let drops=grains.indices.shuffled().prefix(grains.count-target).sorted(by:>)
                for index in drops { grains.remove(at:index).layer.removeFromSuperlayer() }
            }
            appliedDensity=density
        }
        let dt=CGFloat(max(0,min(0.08,previous.map{time-$0} ?? 0)))
        previous=time
        elapsed+=dt
        let wind=userWind+7*sin(elapsed*0.34)+4*sin(elapsed*0.91+0.4)
        for i in grains.indices {
            var s=grains[i]
            s.x+=(wind+s.sway*sin(elapsed*0.94+s.phase))*dt
            let before=s.y
            s.y-=s.speed*dt
            if i%3 == 0, ledges?.catchFlake(x:s.x,from:before,to:s.y) != nil { s.y = -12 }
            if s.y < -10 {
                s.y=bounds.height+s.layer.bounds.height*0.35+CGFloat.random(in:0...58)
                s.x = .random(in:-9...bounds.width+9)
            }
            if s.x < -14 { s.x=bounds.width+13 }
            if s.x > bounds.width+14 { s.x = -13 }
            s.layer.position=CGPoint(x:s.x,y:s.y)
            s.layer.opacity=s.opacity
            if s.spin != 0 { s.layer.setAffineTransform(CGAffineTransform(rotationAngle:s.phase+s.spin*elapsed)) }
            grains[i]=s
        }
    }

    func snapshot() -> [(position: CGPoint, size: CGFloat)] {
        grains.map { ($0.layer.position,$0.layer.bounds.width) }
    }

    func edgeFlakes(in band:CGRect) -> [(point:CGPoint,radius:CGFloat)] {
        grains.compactMap { grain in
            let radius=min(1.45,max(0.52,grain.layer.bounds.width*0.063))
            guard grain.x>=band.minX+radius,grain.x<=band.maxX-radius,
                  grain.y>=band.minY-radius,grain.y<=band.maxY+radius else {return nil}
            return (CGPoint(x:grain.x-band.minX,y:grain.y-band.minY),radius)
        }
    }
}
