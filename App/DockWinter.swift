import AppKit
import CoreGraphics
import ApplicationServices

enum DockWinterLayout {
    static let base:CGFloat=27
    static let corner:CGFloat=16
    static let overlap:CGFloat=9

    private static func axProperty(_ element:AXUIElement,_ key:String) -> CFTypeRef? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,key as CFString,&value) == .success else { return nil }
        return value
    }

    static func measuredDock() -> CGRect? {
        guard AXIsProcessTrusted(), let primary=NSScreen.screens.first,
              let dock=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.dock").first else { return nil }
        let app=AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.12)
        guard let bars=axProperty(app,kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for bar in bars where (axProperty(bar,kAXRoleAttribute) as? String)==kAXListRole {
            guard let p=axProperty(bar,kAXPositionAttribute),CFGetTypeID(p)==AXValueGetTypeID(),
                  let z=axProperty(bar,kAXSizeAttribute),CFGetTypeID(z)==AXValueGetTypeID() else {continue}
            var origin=CGPoint.zero,size=CGSize.zero
            guard AXValueGetValue(p as! AXValue,.cgPoint,&origin),AXValueGetValue(z as! AXValue,.cgSize,&size) else {continue}
            let r=CGRect(x:origin.x,y:primary.frame.maxY-origin.y-size.height,width:size.width,height:size.height)
            if NSScreen.screens.contains(where:{horizontalDock(r,on:$0.frame)}) { return r }
        }
        return nil
    }

    private static func horizontalDock(_ dock:CGRect,on screen:CGRect) -> Bool {
        dock.intersects(screen) && dock.width>screen.width*0.11 && dock.height>12 &&
        dock.height<screen.height*0.22 && dock.minY<screen.minY+40 && dock.maxY>screen.minY+18
    }

    private static func physicalDock() -> CGRect? {
        guard let primary=NSScreen.screens.first else { return nil }
        let p=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.dock").first?.processIdentifier
        let rows=CGWindowListCopyWindowInfo(.optionOnScreenOnly,kCGNullWindowID) as? [[String:Any]] ?? []
        return rows.compactMap { row -> CGRect? in
            guard let p,(row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value==p,
                  (row[kCGWindowLayer as String] as? NSNumber)?.int32Value==CGWindowLevelForKey(.dockWindow),
                  let d=row[kCGWindowBounds as String] as? [String:Any],
                  let q=CGRect(dictionaryRepresentation:d as CFDictionary) else { return nil }
            let r=CGRect(x:q.minX,y:primary.frame.maxY-q.maxY,width:q.width,height:q.height)
            return NSScreen.screens.contains(where:{horizontalDock(r,on:$0.frame)}) ? r:nil
        }.max(by:{ $0.width<$1.width })
    }

    private static func stage(on dock:CGRect) -> CGRect {
        // The visual snow line sits precisely on the Dock's upper edge.
        // The extra backing area lets the snow wrap down behind the rounded Dock corners.
        CGRect(x:dock.minX.rounded(),y:dock.maxY.rounded()-base,width:max(1,dock.width.rounded()),height:112)
    }

    static func frame() -> CGRect? {
        guard let primary=NSScreen.screens.first else { return nil }
        if let dock=measuredDock() ?? physicalDock() { return stage(on:dock) }
        // New macOS versions may expose the Dock as a single full-display surface.
        // An install-time geometry sample is available without prompting for additional access.
        if let sample=UserDefaults.standard.dictionary(forKey:"dockGeometrySample"),
           let sw=sample["screenWidth"] as? Double, let sh=sample["screenHeight"] as? Double,
           let cx=sample["offset"] as? Double, let w=sample["width"] as? Double,
           let y=sample["top"] as? Double, let reserved=sample["reserved"] as? Double,
           let s=NSScreen.screens.first(where:{ abs($0.frame.width-sw)<1 && abs($0.frame.height-sh)<1 &&
                                         abs(($0.visibleFrame.minY-$0.frame.minY)-reserved)<6 }),
           w>0,w<=s.frame.width,y>12 {
            return stage(on:CGRect(x:s.frame.minX+cx,y:s.frame.minY,width:w,height:y))
        }
        let target=NSScreen.screens.max(by:{ ($0.visibleFrame.minY-$0.frame.minY)<($1.visibleFrame.minY-$1.frame.minY) }) ?? primary
        let f=target.frame
        let reserved=target.visibleFrame.minY-f.minY
        let count=UserDefaults(suiteName:"com.apple.dock").map { settings in
            ["persistent-apps","persistent-others","recent-apps"]
                .reduce(1) { $0 + (settings.array(forKey:$1)?.count ?? 0) }
        } ?? 0
        let width=reserved>12 && count>0 ? min(f.width-26,max(240,CGFloat(count)*max(19,reserved-17)+28)) : f.width-26
        let top=reserved>12 ? target.visibleFrame.minY+3 : f.minY+55
        return stage(on:CGRect(x:f.midX-width/2,y:f.minY,width:width,height:top-f.minY))
    }
}

struct DockWinterModel {
    static let truckHeight: CGFloat = 24
    static let threshold = truckHeight * 0.56
    static let meanThreshold:CGFloat=7.8
    enum Pass: Equatable { case gathering, plowing, forming }
    private(set) var banks=Array(repeating:CGFloat(0),count:58)
    private(set) var pass: Pass = .gathering
    private(set) var truck: CGFloat = 0
    private(set) var cargo: CGFloat = 0
    private(set) var formed: [Bool] = [false,false]
    private(set) var leftToRight=true
    private(set) var stage: CGFloat=0
    private(set) var clock: CGFloat=0
    private var routeWidth:CGFloat=520
    private(set) var thrown: CGFloat=0
    var maxSnow: CGFloat { banks.max() ?? 0 }
    var meanSnow: CGFloat { banks.reduce(0,+)/CGFloat(banks.count) }
    var plowDuration: CGFloat { WinterMotion.duration(distance:routeWidth,minimum:9.2) }
    var sleighDuration: CGFloat { WinterMotion.duration(distance:max(0,routeWidth-154)*2,minimum:19.1) }
    var sleighProgress: CGFloat? {
        guard pass == .gathering else { return nil }
        let moment=stage.truncatingRemainder(dividingBy:sleighDuration+2.05)
        guard moment>=0.6 && moment<sleighDuration+0.6 else { return nil }
        return (moment-0.6)/sleighDuration
    }
    var truckInLane: Bool { pass == .plowing }
    func surface(at fraction: CGFloat) -> CGFloat {
        guard (0...1).contains(fraction) else { return 0 }
        return banks[min(banks.count-1,Int(fraction*CGFloat(banks.count)))]
    }
    mutating func deposit(fraction:CGFloat,amount:CGFloat) {
        guard pass == .gathering,(0...1).contains(fraction) else { return }
        let idx=min(banks.count-1,Int(fraction*CGFloat(banks.count)))
        SnowProfile.deposit(amount,into:&banks,bin:idx,cap:23)
    }

    @discardableResult
    mutating func sweep(fraction: CGFloat,direction: CGFloat,shovel: Bool) -> CGFloat {
        guard pass == .gathering, fraction >= 0, fraction <= 1 else { return 0 }
        let index=Int(fraction*CGFloat(banks.count-1))
        let reach=shovel ? 3 : 2
        var removed:CGFloat=0
        for i in max(0,index-reach)...min(banks.count-1,index+reach) {
            let amount=min(banks[i],shovel ? 5 : 1.3)
            banks[i]-=amount
            removed+=amount
        }
        if !shovel { banks[max(0,min(banks.count-1,index+(direction>=0 ? 4 : -4)))]+=removed*0.28 }
        return removed
    }

    mutating func step(_ dt: CGFloat, snowfall: CGFloat=1, naturalDrift:CGFloat=1, pathWidth:CGFloat=520) {
        routeWidth=max(180,pathWidth)
        clock+=dt
        stage+=dt
        switch pass {
        case .gathering:
            for i in banks.indices {
                let drift=max(0,sin(CGFloat(i)*0.26+clock*0.19))
                banks[i]=min(23,banks[i]+dt*snowfall*naturalDrift*(0.39+drift*0.86))
            }
            if maxSnow > Self.threshold && meanSnow>=Self.meanThreshold && sleighProgress==nil {
                stage=0
                truck=leftToRight ? 0 : 1
                cargo=0
                thrown=0
                pass = .plowing
            }
        case .plowing:
            let last=truck
            let p=min(1,stage/plowDuration)
            truck=leftToRight ? p : 1-p
            let a=max(0,min(banks.count-1,Int(min(last,truck)*CGFloat(banks.count-1))))
            let b=max(0,min(banks.count-1,Int(ceil(max(last,truck)*CGFloat(banks.count-1)))))
            for i in a...b {
                cargo+=max(0,banks[i]-0.18)
                banks[i]=0.18
            }
            if p>=1 {
                thrown=cargo
                stage=0
                pass = .forming
            }
        case .forming:
            if stage>1.65 {
                formed[leftToRight ? 1:0]=true
                leftToRight.toggle()
                stage=0
                pass = .gathering
            }
        }
    }
}

final class DockWinterView: NSView {
    static let houseCount=4
    static let dogCount=3
    private(set) var model=DockWinterModel()
    private var last: Double?
    private struct FallingGrain {
        var x:CGFloat
        var y:CGFloat
        var speed:CGFloat
        var radius:CGFloat
        var drift:CGFloat
    }
    private let ground=DockWinterLayout.base
    private let trafficInset:CGFloat=54
    private let powderInset:CGFloat=0
    private var falling: [FallingGrain] = []
    private var sweepFlash: (x:CGFloat,born:CGFloat,direction:CGFloat)?
    override var isOpaque: Bool { false }

    func advance(at time: Double, density: Int) {
        let dt=CGFloat(max(0,min(0.075,last.map{time-$0} ?? 0)))
        let first=last==nil
        last=time
        model.step(dt,snowfall:CGFloat(density)/150,naturalDrift:0.35,pathWidth:bounds.width-trafficInset*2)
        let span=bounds.width-powderInset*2
        if span>180 {
            let n=max(16,min(65,Int(CGFloat(density)*0.26)))
            func grain(atTop:Bool) -> FallingGrain {
                FallingGrain(x:.random(in:0...span),y:atTop ? .random(in:65...110) : .random(in:9...108),
                             speed:.random(in:25...74),radius:.random(in:0.68...1.65),drift:.random(in:-11...11))
            }
            while falling.count<n { falling.append(grain(atTop:!first)) }
            if falling.count>n { falling.removeLast(falling.count-n) }
            for i in falling.indices {
                var f=falling[i]
                f.x+=f.drift*dt
                f.y-=f.speed*dt
                let u=f.x/span
                if f.x<0 || f.x>span || f.y<ground-SnowProfile.lowerAtCorner(f.x,width:span,radius:DockWinterLayout.corner)+model.surface(at:u) {
                    if (0...1).contains(u) { model.deposit(fraction:u,amount:0.55+f.radius*0.33) }
                    f=grain(atTop:true)
                }
                falling[i]=f
            }
        }
        needsDisplay=true
    }

    func sweep(from: CGPoint,to: CGPoint,shovel: Bool) {
        let dx=to.x-from.x
        guard abs(dx)>2,min(from.y,to.y)<30,max(from.y,to.y)>1,bounds.width>100 else { return }
        let removed=model.sweep(fraction:(to.x-powderInset)/(bounds.width-2*powderInset),direction:dx,shovel:shovel)
        if removed>0.3 { sweepFlash=(to.x,model.clock,dx>=0 ? 1 : -1) }
    }

    private let ink=NSColor(srgbRed:0.12,green:0.19,blue:0.32,alpha:1)
    private let snow=NSColor(srgbRed:0.91,green:0.97,blue:1,alpha:1)
    private let frost=NSColor(srgbRed:0.66,green:0.83,blue:0.96,alpha:1)
    private let red=NSColor(srgbRed:0.83,green:0.20,blue:0.31,alpha:1)
    private let gold=NSColor(srgbRed:1,green:0.76,blue:0.40,alpha:1)

    private func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:NSColor) {
        color.setFill(); NSBezierPath(ovalIn:CGRect(x:x,y:y,width:w,height:h)).fill()
    }
    private func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ radius:CGFloat,_ color:NSColor) {
        color.setFill(); NSBezierPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),xRadius:radius,yRadius:radius).fill()
    }
    private func line(_ points:[CGPoint],_ color:NSColor,_ width:CGFloat) {
        guard let first=points.first else { return }
        let p=NSBezierPath(); p.move(to:first)
        for v in points.dropFirst() { p.line(to:v) }
        p.lineWidth=width;p.lineCapStyle = .round;p.lineJoinStyle = .round
        color.setStroke();p.stroke()
    }
    private func poly(_ points:[CGPoint],_ color:NSColor) {
        guard let first=points.first else { return }
        let p=NSBezierPath();p.move(to:first)
        for v in points.dropFirst() { p.line(to:v) }
        p.close();color.setFill();p.fill()
    }
    private func pose(_ x:CGFloat,_ y:CGFloat,_ sx:CGFloat=1,_ sy:CGFloat=1,_ work:()->Void) {
        NSGraphicsContext.saveGraphicsState()
        let t=NSAffineTransform()
        t.transformStruct=NSAffineTransformStruct(m11:sx,m12:0,m21:0,m22:sy,tX:x,tY:y)
        t.concat()
        work()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func cottage(_ scheme:Int) {
        let paints=[NSColor(srgbRed:0.60,green:0.25,blue:0.27,alpha:1),
                    NSColor(srgbRed:0.18,green:0.43,blue:0.43,alpha:1),
                    NSColor(srgbRed:0.23,green:0.34,blue:0.55,alpha:1),
                    NSColor(srgbRed:0.57,green:0.30,blue:0.47,alpha:1)]
        let c=paints[scheme%paints.count]
        oval(-34,-2,68,8,ink.withAlphaComponent(0.19))
        box(-24,4,48,26,3,c)
        poly([CGPoint(x:-28,y:29),CGPoint(x:0,y:49),CGPoint(x:28,y:29)],c)
        box(13,38,7,12,2,ink)
        box(12,47,9,3,1,snow)
        let roof:[CGPoint]=[CGPoint(x:-31,y:29),CGPoint(x:0,y:52),CGPoint(x:31,y:29)]
        line(roof,ink,7);line(roof,frost,5);line(roof.map{CGPoint(x:$0.x,y:$0.y+1)},snow,4.4)
        for x in [-19.0,9.0] {
            box(x,12,10,11,2,ink);box(x+1,13,8,9,1.5,gold)
            line([CGPoint(x:x+5,y:13),CGPoint(x:x+5,y:22)],ink,0.8)
            line([CGPoint(x:x+1,y:17.5),CGPoint(x:x+9,y:17.5)],ink,0.8)
        }
        box(-4,4,8,19,2,ink);box(-2.8,14,5.6,6,1,gold)
        oval(4.6,32,5,5,gold.withAlphaComponent(0.70))
        box(-25,3,50,2,1,snow)
        // Two puffs of chimney smoke, with lightweight drift.
        for i in 0..<2 {
            let f=(model.clock*0.33+CGFloat(i)*0.52).truncatingRemainder(dividingBy:1)
            oval(15+12*f,49+15*f,4+5*f,3+3*f,snow.withAlphaComponent(0.34*(1-f)))
        }
    }

    private func snowman(_ scale:CGFloat) {
        pose(0,0,scale,scale) {
            oval(-15,-1,30,6,ink.withAlphaComponent(0.23))
            oval(-12,0,24,18,frost); oval(-11,2,22,16,snow)
            oval(-9,12,18,15,snow);oval(-7.5,24,15,13,snow)
            for side in [-1.0,1.0] {
                line([CGPoint(x:side*7,y:17),CGPoint(x:side*14,y:24)],ink,1.45)
            }
            oval(-3.8,29.5,1.7,2,ink);oval(2.1,29.5,1.7,2,ink)
            poly([CGPoint(x:0,y:28),CGPoint(x:6,y:27),CGPoint(x:0,y:26)],gold)
            box(-8,22.8,16,3,1.3,red);box(4,15,3.5,9,1.3,red)
            for y in [7.0,11,16] { oval(-0.8,y,1.6,1.6,ink) }
            poly([CGPoint(x:-9,y:35),CGPoint(x:9,y:35),CGPoint(x:2,y:46),CGPoint(x:-4,y:42)],red)
            box(-9,34.5,18,3.5,1.5,snow);oval(0,43,5,5,snow)
        }
    }

    private func plow() {
        oval(-32,-1,57,6,ink.withAlphaComponent(0.24))
        box(-29,2,35,9,4,ink)
        for x in [-24.0,-14,-4] { oval(x,4,6,5,frost) }
        box(-27,10,35,8,3,gold)
        box(-22,15,14,9,2,gold);box(-19.5,17,9,5,1.6,ink)
        box(-15,22,4,2,0.8,red)
        line([CGPoint(x:5,y:13),CGPoint(x:12,y:7)],ink,2.6)
        poly([CGPoint(x:9,y:13),CGPoint(x:17,y:14),CGPoint(x:24,y:0),CGPoint(x:12,y:2)],gold)
        line([CGPoint(x:20,y:1),CGPoint(x:23,y:1.5)],snow,1.6)
    }

    private func dog(_ i:Int) {
        let bodies=[NSColor(srgbRed:0.80,green:0.49,blue:0.24,alpha:1),frost,
                    NSColor(srgbRed:0.63,green:0.38,blue:0.27,alpha:1)]
        let body=bodies[i]
        let p=model.clock*19+CGFloat(i)*1.7
        let lift=abs(sin(p*0.49))*2
        pose(0,lift) {
            line([CGPoint(x:-11,y:9),CGPoint(x:-15,y:11+sin(p)*2),CGPoint(x:-17,y:14+sin(p)*3)],body,2.2)
            for (index,x) in [-8.0,-4.0,3.0,6.0].enumerated() {
                let swing=sin(p+Double(index%2)*Double.pi)*5.5
                line([CGPoint(x:x,y:5),CGPoint(x:x+swing,y:0.7+max(0,cos(p+Double(index)*1.7))*4)],body,2.1)
                oval(x+swing-1,0.6+max(0,cos(p+Double(index)*1.7))*4,2.8,1.65,snow)
            }
            oval(-11,4,20,10,body)
            oval(4,8,11,10,body);oval(10.5,8,7,5,snow)
            oval(7.4,12.5,4,6,ink.withAlphaComponent(0.80));oval(12.4,13.0,1.7,1.7,ink)
            oval(15.7,10.6,2.2,1.8,ink)
            line([CGPoint(x:4,y:6),CGPoint(x:6,y:14)],red,2.1)
        }
    }

    private func santa() {
        let p:[CGPoint]=[CGPoint(x:-23,y:1),CGPoint(x:23,y:1),CGPoint(x:31,y:7),CGPoint(x:32,y:11)]
        line(p,ink,3);line(p,gold,1.45)
        line([CGPoint(x:-17,y:1),CGPoint(x:-14,y:8)],gold,2)
        line([CGPoint(x:13,y:1),CGPoint(x:15,y:8)],gold,2)
        oval(-21,10,15,14,NSColor(srgbRed:0.55,green:0.26,blue:0.15,alpha:1))
        box(-20,16,7,9,1,NSColor(srgbRed:0.33,green:0.63,blue:0.49,alpha:1))
        box(-8,11,19,17,5,red)
        box(-6,14,16,3,1,ink);box(1,14,3,3,0.6,gold)
        oval(-1,22,13,11,snow);oval(1,27,10,8,NSColor(srgbRed:1,green:0.77,blue:0.60,alpha:1))
        oval(8,29.6,1.6,1.6,ink)
        poly([CGPoint(x:-1,y:34),CGPoint(x:10,y:34),CGPoint(x:2,y:42),CGPoint(x:-5,y:39)],red)
        box(-2,33,14,3,1,snow);oval(-6,38,4,4,snow)
        line([CGPoint(x:6,y:22),CGPoint(x:17,y:19)],red,4);oval(15.5,17,4,4,snow)
        poly([CGPoint(x:-26,y:15),CGPoint(x:-19,y:7),CGPoint(x:22,y:7),CGPoint(x:29,y:13),
              CGPoint(x:30,y:18),CGPoint(x:16,y:12),CGPoint(x:-9,y:12),CGPoint(x:-23,y:19)],red)
        line([CGPoint(x:-23,y:13),CGPoint(x:-18,y:8),CGPoint(x:21,y:8),CGPoint(x:28,y:13)],gold,1.4)
        line([CGPoint(x:18,y:19),CGPoint(x:53,y:12),CGPoint(x:89,y:12),CGPoint(x:125,y:12)],gold,1)
        for i in 0..<Self.dogCount { pose(53+CGFloat(i)*36,7) { dog(i) } }
    }

    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        let w=bounds.width
        guard w>200 else { return }
        let left=trafficInset
        let right=w-trafficInset
        let span=right-left
        let base=ground
        let t=model.clock
        guard let g=NSGraphicsContext.current?.cgContext else { return }
        let ledge=CGRect(x:0,y:base,width:w,height:1)
        let continuous=model.banks.map { max(1.15,$0) }
        g.setFillColor(SnowProfile.shadow)
        g.addPath(SnowProfile.wrapped(continuous,at:ledge,radius:DockWinterLayout.corner,overlap:DockWinterLayout.overlap,lift:-1.75));g.fillPath()
        g.setFillColor(SnowProfile.frost)
        g.addPath(SnowProfile.wrapped(continuous,at:ledge,radius:DockWinterLayout.corner,overlap:DockWinterLayout.overlap));g.fillPath()
        g.setStrokeColor(SnowProfile.highlight)
        g.setLineWidth(1.2);g.addPath(SnowProfile.wrapped(continuous,at:ledge,radius:DockWinterLayout.corner,overlap:DockWinterLayout.overlap,lift:0.1));g.strokePath()

        for i in 0..<Self.houseCount {
            let x=left+span*[0.15,0.34,0.61,0.81][i]
            pose(x,base,0.82,0.82) { cottage(i) }
        }
        if model.formed[0] { pose(15,base-SnowProfile.lowerAtCorner(15,width:w,radius:DockWinterLayout.corner)) { snowman(0.82) } }
        if model.formed[1] { pose(w-15,base-SnowProfile.lowerAtCorner(w-15,width:w,radius:DockWinterLayout.corner)) { snowman(0.82) } }

        // The road is shared by two vehicles; only one can be in it at a time.
        if let progress=model.sleighProgress {
            let heading=sin(progress*2*CGFloat.pi)
            let forward=heading>=0
            let wave=progress<=0.5 ? progress*2 : (1-progress)*2
            let scale:CGFloat=0.22+0.78*min(1,abs(heading)*7)
            let opacity=min(1,min(progress*15,(1-progress)*15))
            let clearance:CGFloat=154
            let center=left+clearance*0.5+(span-clearance)*wave
            g.saveGState();g.setAlpha(opacity)
            pose(center+(forward ? -52:52)*scale,base+2,(forward ? 0.86 : -0.86)*scale,0.86) { santa() }
            g.restoreGState()
        }
        if model.truckInLane {
            let direction:CGFloat=model.leftToRight ? 1 : -1
            let x=left+model.truck*span
            let load=min(1,model.cargo/115)
            pose(x,base+1,direction,1) {
                plow()
                oval(17,0,8+13*load,4+9*load,snow)
                for i in 0..<9 {
                    let f=(t*2.9+CGFloat(i)*0.163).truncatingRemainder(dividingBy:1)
                    let dx=18+f*(12+load*14)
                    let y=4+sin(f*CGFloat.pi)*(7+CGFloat(i%3)*2)
                    oval(dx,y,2+CGFloat(i%3)*0.7,2,snow.withAlphaComponent(0.85*(1-f*0.7)))
                }
            }
        } else if model.pass == .forming {
            let progress=min(1,model.stage/1.65)
            let x=model.leftToRight ? w-15 : 15
            for i in 0..<22 {
                let angle=CGFloat(i)*2.39+t*5.3
                let spread=(1-progress)*(11+CGFloat(i%6)*5)
                let y=base+10+progress*12+sin(angle)*spread*0.5
                let r=CGFloat(i%3)+1
                oval(x+cos(angle)*spread,y,r,r,snow.withAlphaComponent(0.82*(1-progress)))
            }
            if progress>0.48 { pose(x,base) { snowman(max(0.1,0.82*(progress-0.48)/0.52)) } }
        }

        for f in falling {
            oval(powderInset+f.x,f.y,f.radius*1.3,f.radius*1.3,snow.withAlphaComponent(0.77))
        }
        if let flash=sweepFlash, t-flash.born<0.38 {
            let e=(t-flash.born)/0.38
            for i in 0..<12 {
                let j=CGFloat(i)
                oval(flash.x+flash.direction*e*(9+j*2)+sin(j*2.9)*8,base+4+sin(e*CGFloat.pi)*(8+j*0.5),2,2,
                     snow.withAlphaComponent(0.83*(1-e)))
            }
        }
    }
}
