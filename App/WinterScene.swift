import AppKit
import QuartzCore

struct IceLedge {
    let id: UInt32
    let rect: CGRect
}

enum WindowLedges {
    static let refreshInterval = 0.095
    struct Window {
        let id: UInt32
        let rect: CGRect
    }

    static func visible(in frame: CGRect, testWindow: UInt32?) -> [IceLedge] {
        guard let primary=NSScreen.screens.first else { return [] }
        let records=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        let own=Int(ProcessInfo.processInfo.processIdentifier)
        let normal=Int(CGWindowLevelForKey(.normalWindow))
        let accepted=Set([normal,Int(CGWindowLevelForKey(.floatingWindow)),
                          Int(CGWindowLevelForKey(.modalPanelWindow)),Int(CGWindowLevelForKey(.utilityWindow))])
        let candidates:[Window]=records.compactMap { w in
            guard let level=w[kCGWindowLayer as String] as? Int,accepted.contains(level),
                  let id=(w[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  ((w[kCGWindowOwnerPID as String] as? Int) != own || level==normal || id==testWindow),
                  (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.04,
                  let box=w[kCGWindowBounds as String] as? [String:Any],
                  let q=CGRect(dictionaryRepresentation:box as CFDictionary)
            else { return nil }
            let rect=CGRect(x:q.minX-frame.minX,y:primary.frame.maxY-q.maxY-frame.minY,width:q.width,height:q.height)
            return Window(id:id,rect:rect)
        }
        return project(candidates,size:frame.size,testWindow:testWindow)
    }

    static func project(_ ordered: [Window], size: CGSize, testWindow: UInt32? = nil) -> [IceLedge] {
        let bounds=CGRect(origin:.zero,size:size)
        var cover: [CGRect] = []
        var result: [IceLedge] = []
        for window in ordered {
            let rect=window.rect
            guard rect.intersects(bounds),rect.width>=45,rect.height>=36 else { continue }
            // A maximized window can touch the menu bar. In that case draw its
            // snow at the top edge inside the safe field, never over menu icons.
            let y=min(rect.maxY,size.height-6)
            defer { cover.append(rect) }
            guard y>4,y>rect.minY+11 else { continue }
            let left=max(1,rect.minX+4),right=min(size.width-1,rect.maxX-4)
            guard right-left>18 else { continue }
            var parts=[left...right]
            if window.id != testWindow {
                for front in cover where front.minY<=y+1 && front.maxY>y-1 {
                    parts=parts.flatMap { p in
                        if p.upperBound<=front.minX || p.lowerBound>=front.maxX { return [p] }
                        var rest: [ClosedRange<CGFloat>] = []
                        if front.minX>p.lowerBound+12 { rest.append(p.lowerBound...front.minX) }
                        if front.maxX<p.upperBound-12 { rest.append(front.maxX...p.upperBound) }
                        return rest
                    }
                }
            }
            if let longest=parts.max(by:{ ($0.upperBound-$0.lowerBound)<($1.upperBound-$1.lowerBound) }),
               longest.upperBound-longest.lowerBound>17 {
                let ledge=IceLedge(id:window.id,rect:CGRect(x:longest.lowerBound,y:y,width:longest.upperBound-longest.lowerBound,height:1))
                if window.id == testWindow { result.insert(ledge,at:0) } else { result.append(ledge) }
            }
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
    private let truck=CALayer()
    private struct Lap { let id:UInt32; let started:Double; var lastBin:Int }
    private var lap: Lap?
    private var lastLap: Double = -10
    private var lastScan: Double = -10
    private var lastPaint: Double = -10
    private var ledges: [IceLedge] = []
    private var focus: UInt32?
    private var puffs: [CAShapeLayer] = []
    private var lastSweep: Double = -10
    private let festiveTints = [CGColor(red:1,green:0.71,blue:0.30,alpha:1),
                                CGColor(red:1,green:0.30,blue:0.44,alpha:1),
                                CGColor(red:0.28,green:0.92,blue:0.66,alpha:1)]
    private let warmTint=CGColor(red:1,green:0.74,blue:0.38,alpha:1)
    var testWindow: UInt32?
    var lightsMode = 0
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
        let truckImg=Self.makeTruck()
        truck.bounds=CGRect(x:0,y:0,width:33,height:20)
        truck.contents=truckImg
        truck.contentsScale=2
        truck.anchorPoint=CGPoint(x:0.5,y:0.05)
        truck.zPosition=7
        truck.isHidden=true
        root.addSublayer(truck)
    }

    func update(at now: Double, frame: CGRect, force: Bool=false) {
        var changed=false
        if force || now-lastScan>=WindowLedges.refreshInterval {
            lastScan=now
            CATransaction.begin();CATransaction.setDisableActions(true)
            ledges=WindowLedges.visible(in:frame,testWindow:testWindow)
            root.frame=CGRect(origin:.zero,size:frame.size)
            let ids=Set(ledges.map(\.id))
            changed=Set(banks.keys) != ids
            for id in Array(banks.keys) where !ids.contains(id) {
                if let gone=banks.removeValue(forKey:id) {
                    for layer in [gone.shade,gone.snow,gone.shine,gone.ice]+gone.bulbs { layer.removeFromSuperlayer() }
                    if (gone.depths.max() ?? 0)>2.5 {
                        for i in 0..<4 {
                            emitSnow(x:gone.ledge.rect.minX+gone.ledge.rect.width*CGFloat(i+1)/5,
                                     y:gone.ledge.rect.minY,toward:i%2==0 ? -1 : 1,count:5)
                        }
                    }
                }
            }
            for ledge in ledges {
                if var old=banks[ledge.id] {
                    changed = changed || old.ledge.rect != ledge.rect
                    old.ledge=ledge
                    banks[ledge.id]=old
                } else {
                    let shade=CAShapeLayer(), snow=CAShapeLayer(), shine=CAShapeLayer()
                    shade.fillColor=SnowProfile.shadow
                    snow.fillColor=SnowProfile.frost
                    shine.fillColor=nil
                    shine.strokeColor=SnowProfile.highlight; shine.lineWidth=1.2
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
                    let starting=(0..<40).map { i in 2.7 + 1.9*abs(sin(CGFloat(i)*0.37+CGFloat(ledge.id%7))) }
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
        updateWindowPlow(at:now)
        if changed || now-lastPaint>=0.09 {
            CATransaction.begin();CATransaction.setDisableActions(true)
            lastPaint=now
            for id in banks.keys {
                guard let bank=banks[id] else { continue }
                let r=bank.ledge.rect
                bank.shade.path=SnowProfile.shape(bank.depths,at:r,lift:-1.75)
                bank.snow.path=SnowProfile.shape(bank.depths,at:r)
                bank.shine.path=SnowProfile.shape(bank.depths,at:r,lift:0.1)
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
                    lights.isHidden = lightsMode == 0
                    if lightsMode != 0 {
                        let c=lightsMode == 1 ? festiveTints[kind] : warmTint
                        lights.fillColor=c
                        lights.shadowColor=c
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

    @discardableResult
    func startWindowPlow(at now:Double) -> Bool {
        guard lap==nil, let id=focus, let bank=banks[id], bank.ledge.rect.width>140 else { return false }
        lap=Lap(id:id,started:now,lastBin:0)
        return true
    }

    private func updateWindowPlow(at now:Double) {
        if lap == nil, now-lastLap>5, let id=focus, let bank=banks[id],
           bank.ledge.rect.width>140 && (bank.depths.max() ?? 0)>7.6 && bank.depths.reduce(0,+)>155 {
            lap=Lap(id:id,started:now,lastBin:0)
        }
        guard var pass=lap,var bank=banks[pass.id] else { lap=nil;truck.isHidden=true;return }
        let r=bank.ledge.rect
        let duration=WinterMotion.duration(distance:r.width,minimum:3.8)
        let progress=min(1,max(0,(now-pass.started)/duration))
        let idx=min(bank.depths.count-1,Int(progress*Double(bank.depths.count-1)))
        let x=r.minX+CGFloat(progress)*r.width
        CATransaction.begin();CATransaction.setDisableActions(true)
        truck.isHidden=false;truck.position=CGPoint(x:x,y:r.minY+1.6)
        var swept:CGFloat=0
        for i in pass.lastBin...max(pass.lastBin,idx) {
            swept+=max(0,bank.depths[i]-0.6)
            bank.depths[i]=min(0.6,bank.depths[i])
        }
        pass.lastBin=idx;lap=pass
        banks[pass.id]=bank
        CATransaction.commit()
        if swept>0.9 && now-lastSweep>0.08 {
            lastSweep=now
            emitSnow(x:x+12,y:r.minY+2,toward:1,count:5)
        }
        if progress>=1 { lap=nil;lastLap=now;truck.isHidden=true }
    }

    private static func makeTruck() -> CGImage? {
        guard let g=CGContext(data:nil,width:66,height:40,bitsPerComponent:8,bytesPerRow:264,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.scaleBy(x:2,y:2)
        let dark=CGColor(red:0.11,green:0.18,blue:0.31,alpha:1)
        let amber=CGColor(red:1,green:0.65,blue:0.21,alpha:1)
        func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat,_ color:CGColor) {
            g.setFillColor(color)
            g.addPath(CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil))
            g.fillPath()
        }
        box(1,1,23,8,4,dark);box(2,7,21,7,2,amber)
        box(5,12,11,7,2,amber);box(7,13,7,4,1,dark)
        for x in [5.0,11,17] { box(x,3,4,4,2,CGColor(gray:0.75,alpha:1)) }
        g.setFillColor(amber);g.move(to:CGPoint(x:23,y:9));g.addLine(to:CGPoint(x:30,y:12))
        g.addLine(to:CGPoint(x:32,y:1));g.addLine(to:CGPoint(x:24,y:1));g.closePath();g.fillPath()
        return g.makeImage()
    }

    @discardableResult
    func sweep(from: CGPoint, to: CGPoint, shovel: Bool, at time: Double) -> CGFloat {
        let dx=to.x-from.x
        let length=hypot(dx,to.y-from.y)
        guard length>1.8 else { return 0 }
        let radius:CGFloat=shovel ? 24 : 18
        var cleared:CGFloat=0
        for ledge in ledges {
            let r=ledge.rect
            guard max(from.y,to.y)>=r.minY-6, min(from.y,to.y)<=r.minY+radius,
                  max(from.x,to.x)>=r.minX-radius,min(from.x,to.x)<=r.maxX+radius,
                  var bank=banks[ledge.id] else { continue }
            let left=min(from.x,to.x)-radius*0.5
            let right=max(from.x,to.x)+radius*0.5
            var moved:CGFloat=0
            for i in bank.depths.indices {
                let x=r.minX+CGFloat(i)*r.width/CGFloat(bank.depths.count-1)
                guard x>=left && x<=right else { continue }
                let amount=min(bank.depths[i],shovel ? 9 : min(2.7,length*0.14))
                bank.depths[i]-=amount;moved+=amount
            }
            if !shovel && moved>0 {
                let end=dx>=0 ? right+8 : left-8
                let n=min(bank.depths.count-1,max(0,Int((end-r.minX)/r.width*CGFloat(bank.depths.count-1))))
                bank.depths[n]=min(12,bank.depths[n]+moved*0.30)
            }
            cleared+=moved
            banks[ledge.id]=bank
            if moved>0.35 && time-lastSweep>0.032 {
                lastSweep=time
                emitSnow(x:max(r.minX,min(r.maxX,to.x)),y:r.minY+3,toward:dx>=0 ? 1 : -1,
                         count:shovel ? 13 : 7)
            }
        }
        return cleared
    }

    private func emitSnow(x: CGFloat,y: CGFloat,toward: CGFloat,count:Int) {
        for _ in 0..<min(count,max(0,100-puffs.count)) {
            let dot=CAShapeLayer()
            let r=CGFloat.random(in:0.54...2.1)
            dot.path=CGPath(ellipseIn:CGRect(x:-r,y:-r,width:r*2,height:r*2),transform:nil)
            dot.fillColor=CGColor(red:0.86,green:0.94,blue:1,alpha:0.95)
            dot.position=CGPoint(x:x+CGFloat.random(in:-9...9),y:y+CGFloat.random(in:-3...5))
            dot.opacity=0;dot.zPosition=8
            root.addSublayer(dot);puffs.append(dot)
            let travel=CAKeyframeAnimation(keyPath:"position")
            let origin=dot.position, distance=CGFloat.random(in:12...59)*toward
            travel.values=[NSValue(point:origin),NSValue(point:CGPoint(x:origin.x+distance*0.58,y:origin.y+CGFloat.random(in:7...22))),
                           NSValue(point:CGPoint(x:origin.x+distance,y:origin.y-40))]
            travel.keyTimes=[0,0.32,1]
            let fade=CAKeyframeAnimation(keyPath:"opacity")
            fade.values=[0.92,0.74,0];fade.keyTimes=[0,0.49,1]
            let motion=CAAnimationGroup()
            motion.animations=[travel,fade];motion.duration=0.57
            travel.duration=0.57;fade.duration=0.57
            dot.add(motion,forKey:"snow-powder")
            DispatchQueue.main.asyncAfter(deadline:.now()+0.60) { [weak self, weak dot] in
                guard let dot else { return };dot.removeFromSuperlayer()
                self?.puffs.removeAll { $0 === dot }
            }
        }
    }

    func catchFlake(x: CGFloat, from: CGFloat, to: CGFloat) -> CGFloat? {
        for l in ledges where x>l.rect.minX && x<l.rect.maxX && from>=l.rect.minY && to<l.rect.minY {
            guard var bank=banks[l.id] else { continue }
            let idx=min(bank.depths.count-1,Int((x-l.rect.minX)/l.rect.width*CGFloat(bank.depths.count)))
            SnowProfile.deposit(0.66,into:&bank.depths,bin:idx)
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
