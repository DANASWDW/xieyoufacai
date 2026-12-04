import AppKit
import QuartzCore

struct IceLedge {
    let id: UInt32
    let rect: CGRect
}

enum WindowLedges {
    static func visible(in frame: CGRect, testWindow: UInt32?) -> [IceLedge] {
        guard let primary=NSScreen.screens.first else { return [] }
        let records=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        let own=Int(ProcessInfo.processInfo.processIdentifier)
        var cover: [CGRect] = []
        var result: [IceLedge] = []
        for w in records {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let id=(w[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let box=w[kCGWindowBounds as String] as? [String:Any],
                  let q=CGRect(dictionaryRepresentation:box as CFDictionary), q.width>=120, q.height>=85
            else { continue }
            let rect=CGRect(x:q.minX-frame.minX,y:primary.frame.maxY-q.maxY-frame.minY,width:q.width,height:q.height)
            let ownWindow=(w[kCGWindowOwnerPID as String] as? Int) == own
            let y=rect.maxY
            defer { if rect.intersects(CGRect(origin:.zero,size:frame.size)) { cover.append(rect) } }
            guard (!ownWindow || id==testWindow), y>8, y<frame.height-10 else { continue }
            let left=max(3,rect.minX+6), right=min(frame.width-3,rect.maxX-6)
            guard right-left>60 else { continue }
            if id == testWindow {
                result.insert(IceLedge(id:id,rect:CGRect(x:left,y:y,width:right-left,height:1)),at:0)
                if result.count>8 { result.removeLast() }
                continue
            }
            if result.count>=8 { if testWindow==nil { break }; continue }
            var parts=[left...right]
            for front in cover where front.minY<=y+1 && front.maxY>y-1 {
                parts=parts.flatMap { p in
                    if p.upperBound<=front.minX || p.lowerBound>=front.maxX { return [p] }
                    var rest: [ClosedRange<CGFloat>] = []
                    if front.minX>p.lowerBound+25 { rest.append(p.lowerBound...front.minX) }
                    if front.maxX<p.upperBound-25 { rest.append(front.maxX...p.upperBound) }
                    return rest
                }
            }
            if let longest=parts.max(by:{ ($0.upperBound-$0.lowerBound)<($1.upperBound-$1.lowerBound) }),
               longest.upperBound-longest.lowerBound>52 {
                result.append(IceLedge(id:id,rect:CGRect(x:longest.lowerBound,y:y,width:longest.upperBound-longest.lowerBound,height:1)))
            }
            if result.count>=8 && testWindow==nil { break }
        }
        return result
    }
}

// Each ledge uses a small shape layer. Only anonymous window geometry is read.
final class FrostScene {
    private struct Bank {
        var ledge: IceLedge
        var depths: [CGFloat]
        let snow: CAShapeLayer
        let shine: CAShapeLayer
        let shade: CAShapeLayer
        let ice: CAShapeLayer
        let bulbs: [CAShapeLayer]
    }
    private var banks: [UInt32:Bank] = [:]
    private let root=CALayer()
    private let man=CALayer()
    private var lastScan: Double = -10
    private var lastPaint: Double = -10
    private var ledges: [IceLedge] = []
    private var focus: UInt32?
    var testWindow: UInt32?
    var lightsEnabled = false
    var hasSnowman: Bool { !man.isHidden }
    func snowmanPosition() -> CGPoint { man.position }
    func bankDepth(on id: UInt32) -> CGFloat { banks[id]?.depths.max() ?? 0 }
    func tracked(_ id: UInt32) -> CGRect? { banks[id]?.ledge.rect }
    func remove() { root.removeFromSuperlayer() }

    init(parent: CALayer) {
        root.frame=parent.bounds
        root.zPosition=3
        parent.addSublayer(root)
        man.bounds=CGRect(x:0,y:0,width:47,height:63)
        man.anchorPoint=CGPoint(x:0.5,y:0.03)
        man.contentsGravity = .resizeAspect
        man.contents=Self.makeMan()
        man.contentsScale=2
        man.isHidden=true
        man.zPosition=6
        root.addSublayer(man)
    }

    func update(at now: Double, frame: CGRect) {
        if now-lastScan>=0.21 {
            lastScan=now
            CATransaction.begin();CATransaction.setDisableActions(true)
            ledges=WindowLedges.visible(in:frame,testWindow:testWindow)
            root.frame=CGRect(origin:.zero,size:frame.size)
            let ids=Set(ledges.map(\.id))
            for id in Array(banks.keys) where !ids.contains(id) {
                if let gone=banks.removeValue(forKey:id) {
                    for layer in [gone.shade,gone.snow,gone.shine,gone.ice]+gone.bulbs { layer.removeFromSuperlayer() }
                }
            }
            for ledge in ledges {
                if var old=banks[ledge.id] {
                    old.ledge=ledge
                    banks[ledge.id]=old
                } else {
                    let shade=CAShapeLayer(), snow=CAShapeLayer(), shine=CAShapeLayer()
                    shade.fillColor=CGColor(red:0.025,green:0.10,blue:0.20,alpha:0.28)
                    snow.fillColor=CGColor(red:0.86,green:0.94,blue:1,alpha:0.98)
                    shine.fillColor=nil
                    shine.strokeColor=CGColor(gray:1,alpha:0.93); shine.lineWidth=1.2
                    let ice=CAShapeLayer()
                    ice.fillColor=CGColor(red:0.65,green:0.86,blue:1,alpha:0.76)
                    let bulbs=[CGColor(red:1,green:0.72,blue:0.26,alpha:1),
                               CGColor(red:1,green:0.39,blue:0.29,alpha:1),
                               CGColor(red:0.38,green:0.86,blue:0.72,alpha:1)].map { tint -> CAShapeLayer in
                        let layer=CAShapeLayer()
                        layer.fillColor=tint;layer.shadowColor=tint;layer.shadowOpacity=0.7;layer.shadowRadius=3
                        layer.shadowOffset = .zero
                        return layer
                    }
                    for l in [shade,snow,shine,ice]+bulbs { root.addSublayer(l) }
                    let starting=(0..<40).map { i in 1.2 + 1.65*abs(sin(CGFloat(i)*0.37+CGFloat(ledge.id%7))) }
                    banks[ledge.id]=Bank(ledge:ledge,depths:starting,snow:snow,shine:shine,shade:shade,ice:ice,bulbs:bulbs)
                }
            }
            if let selected=ledges.first(where:{ $0.id == testWindow }) ?? ledges.first(where:{ $0.rect.maxY < frame.height-60 && $0.rect.width>90 }) {
                focus=selected.id
                let lx=selected.rect.minX+selected.rect.width*0.64
                man.position=CGPoint(x:lx,y:selected.rect.minY+4)
                man.isHidden=false
            } else { focus=nil;man.isHidden=true }
            CATransaction.commit()
        }
        if now-lastPaint>=0.11 {
            CATransaction.begin();CATransaction.setDisableActions(true)
            lastPaint=now
            for id in banks.keys {
                guard let bank=banks[id] else { continue }
                let r=bank.ledge.rect
                func profile(lift: CGFloat) -> CGPath {
                    let p=CGMutablePath()
                    p.move(to:CGPoint(x:r.minX,y:r.minY-1+lift))
                    for (i,d) in bank.depths.enumerated() {
                        let x=r.minX+r.width*CGFloat(i)/CGFloat(bank.depths.count-1)
                        let taper=min(1,CGFloat(min(i,bank.depths.count-1-i)+1)/4)
                        p.addLine(to:CGPoint(x:x,y:r.minY+d*taper+lift))
                    }
                    p.addLine(to:CGPoint(x:r.maxX,y:r.minY-1+lift))
                    p.closeSubpath()
                    return p
                }
                bank.shade.path=profile(lift:-1.75)
                bank.snow.path=profile(lift:0)
                bank.shine.path=profile(lift:0.1)
                let icicles=CGMutablePath()
                for (idx,depth) in bank.depths.enumerated() where depth>4 && idx%4==1 {
                    let x=r.minX+r.width*CGFloat(idx)/CGFloat(bank.depths.count-1)
                    icicles.move(to:CGPoint(x:x-1.8,y:r.minY+1))
                    icicles.addLine(to:CGPoint(x:x+1,y:r.minY-depth*0.85))
                    icicles.addLine(to:CGPoint(x:x+2.0,y:r.minY+1))
                    icicles.closeSubpath()
                }
                bank.ice.path=icicles
                for (kind,lights) in bank.bulbs.enumerated() {
                    lights.isHidden = !lightsEnabled
                    if lightsEnabled {
                        let dots=CGMutablePath()
                        let count=Int(r.width/21)
                        for i in 0..<count where i%3==kind {
                            dots.addEllipse(in:CGRect(x:r.minX+10+CGFloat(i)*21,y:r.minY-4,width:4,height:5))
                        }
                        lights.path=dots
                        lights.opacity=Float(0.78+0.20*sin(now*2.2+Double(kind)*2))
                    }
                }
            }
            if let focus,let bank=banks[focus] {
                let i=Int(CGFloat(bank.depths.count-1)*0.64)
                man.position=CGPoint(x:man.position.x,y:bank.ledge.rect.minY+bank.depths[i]-0.7)
            }
            CATransaction.commit()
        }
    }

    func catchFlake(x: CGFloat, from: CGFloat, to: CGFloat) -> CGFloat? {
        for l in ledges where x>l.rect.minX && x<l.rect.maxX && from>=l.rect.minY && to<l.rect.minY {
            guard var bank=banks[l.id] else { continue }
            let idx=min(bank.depths.count-1,Int((x-l.rect.minX)/l.rect.width*CGFloat(bank.depths.count)))
            bank.depths[idx]=min(12,bank.depths[idx]+0.66)
            for neighbor in [idx-1,idx+1] where bank.depths.indices.contains(neighbor) {
                bank.depths[neighbor]=min(12,bank.depths[neighbor]+0.27)
            }
            banks[l.id]=bank
            return l.rect.minY
        }
        return nil
    }

    private static func makeMan() -> CGImage? {
        let w=94,h=126
        guard let g=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                             space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        g.scaleBy(x:2,y:2)
        func color(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat,_ a:CGFloat=1) -> CGColor {
            CGColor(red:r,green:g,blue:b,alpha:a)
        }
        func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ c:CGColor) {
            g.setFillColor(c);g.fillEllipse(in:CGRect(x:x,y:y,width:w,height:h))
        }
        func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat,_ c:CGColor) {
            g.setFillColor(c)
            g.addPath(CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil));g.fillPath()
        }
        let black=color(0.05,0.10,0.20),red=color(0.77,0.12,0.22)
        g.setStrokeColor(color(0.32,0.17,0.12));g.setLineWidth(1.65);g.setLineCap(.round)
        for sign in [-1.0,1.0] {
            let side:CGFloat=sign
            g.move(to:CGPoint(x:23+side*9,y:22));g.addLine(to:CGPoint(x:23+side*20,y:35))
            g.move(to:CGPoint(x:23+side*16,y:30));g.addLine(to:CGPoint(x:23+side*15,y:36))
        }
        g.strokePath()
        oval(6,2,35,7,color(0.12,0.24,0.40,0.26))
        oval(10,5,27,25,color(0.75,0.86,0.96))
        oval(11,7,25,23,color(0.91,0.96,1))
        oval(13,23,22,19,color(0.97,0.99,1))
        oval(15,35,18,16,color(0.97,0.99,1))
        box(13.5,33,22,4,2,red);box(29,24,4,13,1.5,red)
        oval(18.5,43,2.35,2.8,black);oval(26.5,43,2.35,2.8,black)
        oval(22,21,2.5,2.5,black);oval(22,16,2.5,2.5,black);oval(22,11,2.5,2.5,black)
        g.setFillColor(color(1,0.53,0.16));g.move(to:CGPoint(x:23,y:42));g.addLine(to:CGPoint(x:31.5,y:40))
        g.addLine(to:CGPoint(x:23,y:39));g.closePath();g.fillPath()
        box(12,48,25,3,1.2,black);box(16.5,49.5,16,9,2,black);box(16.5,50,16,2,0.7,red)
        return g.makeImage()
    }
}

final class CabinBackdropView: NSView {
    let image: NSImage
    init(frame: NSRect, image: NSImage) { self.image=image;super.init(frame:frame) }
    required init?(coder:NSCoder) { return nil }
    override var isOpaque: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed:0.045,green:0.09,blue:0.21,alpha:1).setFill()
        bounds.fill()
        guard image.size.width>0,image.size.height>0 else { return }
        let scale=max(bounds.width/image.size.width,bounds.height/image.size.height)
        let size=CGSize(width:image.size.width*scale,height:image.size.height*scale)
        image.draw(in:CGRect(x:(bounds.width-size.width)/2,y:(bounds.height-size.height)/2,width:size.width,height:size.height))
    }
}
