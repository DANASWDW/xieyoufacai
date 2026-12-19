import AppKit
import CoreGraphics
import ApplicationServices

enum DockWinterLayout {
    static let base:CGFloat=43
    static let height:CGFloat=180
    static let corner:CGFloat=16
    static let overlap:CGFloat=9
    static let endFit=SnowProfile.EndFit(closeInset:2.55,exposedCap:2.35,blendWidth:42)

    static func snowOutline(_ depths:[CGFloat], in ledge:CGRect, lift:CGFloat=0)->CGPath {
        SnowProfile.wrapped(depths,at:ledge,radius:corner,overlap:overlap,lift:lift,endFit:endFit)
    }

    struct MeltThread {
        let x: CGFloat
        let seam: CGFloat
        let drop: CGFloat
        let width: CGFloat
        let tilt: CGFloat
        let seed: CGFloat
    }
    struct MeltDrop {
        let x: CGFloat
        let y: CGFloat
        let opacity: CGFloat
    }

    static func seamHeight(at x: CGFloat,width: CGFloat)->CGFloat {
        base-SnowProfile.lowerAtCorner(x,width:width,radius:corner)
    }

    static func meltHemDepth(at x: CGFloat,width: CGFloat)->CGFloat {
        let edge=max(0,min(x,width-x))
        let t=min(1,edge/39), ease=t*t*(3-2*t)
        let ripple=1.65*sin(x*0.036)+0.91*sin(x*0.088+1.41)
        return 6.2+ease*(9.1+ripple)
    }

    static func meltHem(width: CGFloat,depthScale: CGFloat=1)->CGPath {
        let outline=CGMutablePath()
        guard width>140 else { return outline }
        // Fine sampling at the rounded corners, broad smooth sampling on the long rail.
        let edge=(0...50).flatMap { i -> [CGFloat] in
            let dx=CGFloat(i)/3
            return [dx,width-dx]
        }
        let count=max(24,Int(width/5))
        let middle=(0...count).map { width*CGFloat($0)/CGFloat(count) }
        let xs=Set(edge+middle).sorted()
        outline.move(to:CGPoint(x:0,y:seamHeight(at:0,width:width)+0.68))
        for x in xs.dropFirst() { outline.addLine(to:CGPoint(x:x,y:seamHeight(at:x,width:width)+0.68)) }
        for x in xs.reversed() {
            outline.addLine(to:CGPoint(x:x,y:seamHeight(at:x,width:width)-depthScale*meltHemDepth(at:x,width:width)))
        }
        outline.closeSubpath()
        return outline
    }

    static func meltThreads(width: CGFloat) -> [MeltThread] {
        guard width>140 else { return [] }
        let left:[(CGFloat,CGFloat,CGFloat)]=[(2.8,4.8,1.35),(6.7,7.25,1.94),(12.1,5.7,1.60),(17.5,3.5,1.24)]
        let right:[(CGFloat,CGFloat,CGFloat)]=[(3.2,5.6,1.55),(7.2,6.6,1.82),(11.7,4.9,1.45),(16.7,3.8,1.28)]
        let edges=[left,right].enumerated().flatMap { side, stitches in
            stitches.enumerated().map { i, stitch in
                let x=side==0 ? stitch.0 : width-stitch.0
                let y=seamHeight(at:x,width:width)-3.0
                let tilt: CGFloat=(side==0 ? -1.0 : 1.0)*(0.26+CGFloat(i)*0.13)
                let seed=CGFloat(i)*0.79+CGFloat(side)*1.31
                return MeltThread(x:x,seam:y,drop:stitch.1,width:stitch.2,tilt:tilt,seed:seed)
            }
        }
        let n=max(4,Int((width-64)/59))
        let center=(0..<n).map { i -> MeltThread in
            let j=CGFloat(i)
            let offset=(i%3==0 ? -0.22 : (i%3==1 ? 0.14 : 0.31))
            let x=32+(width-64)*(j+0.5+offset)/CGFloat(n)
            let y=seamHeight(at:x,width:width)-meltHemDepth(at:x,width:width)+1.6
            let length=3.25+CGFloat((i*13)%9)*0.42
            return MeltThread(x:x,seam:y,drop:length,width:1.1+CGFloat((i*3)%7)*0.14,
                              tilt:0.66*sin(j*2.49),seed:(j*1.73+0.89).truncatingRemainder(dividingBy:4.95))
        }
        return edges+center
    }

    static func meltDrop(_ thread: MeltThread, at time: CGFloat) -> MeltDrop? {
        let age=(max(0,time)+thread.seed).truncatingRemainder(dividingBy:4.95)
        let flight: CGFloat=0.99
        let travel=(age-1.05)/flight
        guard travel>=0,travel<=1 else { return nil }
        let fall=2.2*travel+max(8,thread.seam-thread.drop-4.3)*travel*travel
        let y=thread.seam-thread.drop-fall
        guard y>1 else { return nil }
        let fadeIn=min(1,travel/0.13)
        let fadeOut=max(0,min(1,(1-travel)/0.36))
        return MeltDrop(x:thread.x+thread.tilt*(1+travel*0.7),y:y,opacity:0.94*fadeIn*fadeOut)
    }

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
        CGRect(x:dock.minX.rounded(),y:dock.maxY.rounded()-base,width:max(1,dock.width.rounded()),height:height)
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

// A lap retains its powder budget and spin through the window-to-Dock handoff.
struct PlowSnowball {
    private(set) var radius:CGFloat=0
    private(set) var snow:CGFloat=0
    private(set) var spin:CGFloat=0

    mutating func roll(swept:CGFloat,distance:CGFloat,dt:CGFloat) {
        snow+=max(0,swept)
        let target:CGFloat = snow>0.05 ? min(18.5,2.1+2.42*pow(snow,1.0/3.0)) : 0
        radius += (target-radius)*(1-exp(-7*max(0,dt)))
        if radius>=0.7 {
            spin=(spin-max(0,distance)/max(1.7,radius)).truncatingRemainder(dividingBy:2 * .pi)
        }
    }

    static let image:CGImage? = {
        let size=84
        guard let g=CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,
                              space:CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        let disk=CGRect(x:2,y:2,width:80,height:80)
        g.saveGState()
        g.addEllipse(in:disk);g.clip()
        let colors=[CGColor(red:1,green:1,blue:1,alpha:1),
                    CGColor(red:0.86,green:0.95,blue:1,alpha:1),
                    CGColor(red:0.54,green:0.75,blue:0.90,alpha:1)] as CFArray
        if let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors,locations:[0,0.60,1]) {
            g.drawRadialGradient(gradient,startCenter:CGPoint(x:32,y:54),startRadius:2,
                                 endCenter:CGPoint(x:42,y:42),endRadius:43,options:.drawsAfterEndLocation)
        }
        for i in 0..<25 {
            let angle=CGFloat(i)*2.39996
            let dist=34*sqrt(CGFloat(i)/25)
            let r=CGFloat(2+i%4)
            g.setFillColor(i%3==0 ? CGColor(red:0.52,green:0.73,blue:0.90,alpha:0.52)
                                 : CGColor(red:1,green:1,blue:1,alpha:0.76))
            g.fillEllipse(in:CGRect(x:42+cos(angle)*dist-r/2,y:42+sin(angle)*dist-r/2,width:r*1.4,height:r))
        }
        g.restoreGState()
        g.setStrokeColor(CGColor(red:0.84,green:0.95,blue:1,alpha:0.95))
        g.setLineWidth(2);g.strokeEllipse(in:disk)
        return g.makeImage()
    }()
}

struct DockPlowLaunch {
    let window: UInt32
    let point: CGPoint
    let direction: CGFloat
    var ball=PlowSnowball()

    static func canLand(from point:CGPoint,on frame:CGRect)->Bool {
        point.x >= frame.minX+1 && point.x <= frame.maxX-1 &&
            point.y > landingY(x:point.x,on:frame)+4 && frame.width>200
    }
    static func landingY(x:CGFloat,on frame:CGRect)->CGFloat {
        frame.minY+DockWinterLayout.seamHeight(at:x-frame.minX,width:frame.width)+1.6
    }
}

struct DockPlowRelay {
    let launch: DockPlowLaunch
    let frame: CGRect
    let began: Double
    let fall: Double
    let endX: CGFloat

    init(launch:DockPlowLaunch,frame:CGRect,began:Double) {
        self.launch=launch;self.frame=frame;self.began=began
        let height=launch.point.y-DockPlowLaunch.landingY(x:launch.point.x,on:frame)
        fall=min(1.80,max(0.26,sqrt(Double(max(0,height))/350)))
        endX=launch.direction>0 ? frame.maxX-1 : frame.minX+1
    }

    func sample(at now:Double)->(point:CGPoint,onDock:Bool,done:Bool) {
        let elapsed=max(0,now-began)
        let from=launch.point
        let y=DockPlowLaunch.landingY(x:from.x,on:frame)
        if elapsed < fall {
            let u=CGFloat(elapsed/fall)
            return (CGPoint(x:from.x,y:from.y+(y-from.y)*u*u),false,false)
        }
        let distance=min(abs(endX-from.x),WinterMotion.vehicleSpeed*CGFloat(elapsed-fall))
        let x=from.x+launch.direction*distance
        return (CGPoint(x:x,y:DockPlowLaunch.landingY(x:x,on:frame)),true,distance>=abs(endX-from.x))
    }
}

struct DockSantaDelivery {
    static let interval: CGFloat = 30
    static let firstFlight: CGFloat = 5
    static let giftCount = 15
    static let spriteScale: CGFloat = 0.86
    private static let offscreen: CGFloat = 132

    struct Sleigh {
        let x: CGFloat
        let y: CGFloat
        let direction: CGFloat
    }

    struct Gift {
        let index: Int
        let cycle: Int
        let x: CGFloat
        let y: CGFloat
        let angle: CGFloat
        let style: Int
        let opacity: CGFloat
        let landed: Bool
    }

    struct Drop {
        let id: Int
        let landedAt: CGFloat
        let fraction: CGFloat
        let style: Int
        let tilt: CGFloat
    }

    private func release(_ i:Int, cycle:Int) -> (launch:Sleigh, release:CGFloat, fall:CGFloat, end:CGFloat, tilt:CGFloat) {
        let jitter=CGFloat((cycle%19*17+i*11)%19-9)*0.00048
        let fraction=0.08+0.82*CGFloat(i)/CGFloat(Self.giftCount-1)+jitter
        let progress=(Self.offscreen+width*fraction)/(width+2*Self.offscreen)
        let launch=position(progress,cycle:cycle)
        let origin=launch.x-launch.direction*15
        let drift=17+CGFloat((i*7+cycle%23)%23)
        return (launch,progress*duration,1.16+CGFloat(i%4)*0.13,
                min(width-14,max(14,origin+launch.direction*drift)),
                launch.direction*(CGFloat((i*13)%19)-9))
    }

    func drops(cycle:Int) -> [Drop] {
        guard width>200 else {return []}
        let start=Self.firstFlight+CGFloat(cycle)*Self.interval
        return (0..<Self.giftCount).map { i in
            let item=release(i,cycle:cycle)
            return Drop(id:cycle*Self.giftCount+i,landedAt:start+item.release+item.fall,
                        fraction:item.end/width,style:(i+cycle)%5,tilt:item.tilt)
        }
    }

    let width: CGFloat
    let height: CGFloat
    let ground: CGFloat
    var duration: CGFloat { min(29,max(13,(width+2*Self.offscreen)/82)) }

    private func phase(at time: CGFloat) -> (age: CGFloat, cycle: Int)? {
        let elapsed=time-Self.firstFlight
        guard width>200,height>=150,elapsed>=0 else { return nil }
        return (elapsed.truncatingRemainder(dividingBy:Self.interval),Int(elapsed/Self.interval))
    }

    private func position(_ progress: CGFloat, cycle: Int) -> Sleigh {
        let direction:CGFloat=cycle.isMultiple(of:2) ? 1 : -1
        let track = -Self.offscreen+(width+2*Self.offscreen)*progress
        let rise=3.4*sin(progress*2*CGFloat.pi)+1.2*sin(progress*6*CGFloat.pi)
        return Sleigh(x:direction>0 ? track : width-track,y:height-44+rise,direction:direction)
    }

    func sleigh(at time: CGFloat) -> Sleigh? {
        guard let phase=phase(at:time),phase.age<duration else { return nil }
        return position(phase.age/duration,cycle:phase.cycle)
    }

    func gifts(at time: CGFloat, snowHeight: (CGFloat)->CGFloat) -> [Gift] {
        guard let phase=phase(at:time) else { return [] }
        let previousAge=phase.age+Self.interval
        // On wide displays, a few parcels can still be settling when the next flight starts.
        let previous = phase.cycle>0 && previousAge<duration+11
            ? gifts(age:previousAge,cycle:phase.cycle-1,snowHeight:snowHeight) : []
        return previous+gifts(age:phase.age,cycle:phase.cycle,snowHeight:snowHeight)
    }

    private func gifts(age flightAge: CGFloat, cycle: Int, snowHeight: (CGFloat)->CGFloat) -> [Gift] {
        return (0..<Self.giftCount).compactMap { i in
            // Release from the back of the existing sleigh instead of from a separate emitter.
            let (launch,release,fall,landingX,tilt)=release(i,cycle:cycle)
            let age=flightAge-release
            guard age>=0,age<fall+0.38 else { return nil }
            let progress=min(1,age/fall)
            let origin=launch.x-launch.direction*15
            let x=origin+(landingX-origin)*progress
            let floor=ground+snowHeight(landingX/width)
            let rest=max(0,age-fall)
            let bounce=rest<0.38 ? 3.6*sin(rest/0.38*CGFloat.pi) : 0
            let source=launch.y+8
            let y=floor+(source-floor)*(1-progress*progress)+bounce
            let spin=launch.direction*42*sin(progress*5+CGFloat(i))*(1-progress)
            return Gift(index:i,cycle:cycle,x:x,y:y,angle:tilt+spin,style:(i+cycle)%5,
                        opacity:1,landed:age>=fall)
        }
    }
}

struct DockGiftCollector {
    static let minimumRest:CGFloat=180
    static let outingInterval:CGFloat=90
    static let outingLimit=12
    static let groundReserve=40
    static let maturePlowReserve=24
    static let layerHeight:CGFloat=8.4
    static let handTime:CGFloat=0.52
    static let reachTime:CGFloat=0.48

    struct Pickup {
        let drop:DockSantaDelivery.Drop
        let time:CGFloat
    }
    struct Walk {
        let from:CGFloat
        let to:CGFloat
        let born:CGFloat
        let ends:CGFloat
        let side:Int
        var pickups:[Pickup]
        func fraction(at time:CGFloat) -> CGFloat {
            let p=min(1,max(0,(time-born)/(ends-born)))
            return from+(to-from)*p
        }
    }
    struct Throw {
        let drop:DockSantaDelivery.Drop
        let born:CGFloat
        let release:CGFloat
        let ends:CGFloat
        let pickupOnly:Bool
    }

    private(set) var pending:[DockSantaDelivery.Drop]=[]
    private(set) var layers:[UInt8]=[]
    private(set) var carriedOffCount=0
    private(set) var walk:Walk?
    private(set) var held:DockSantaDelivery.Drop?
    private(set) var toss:Throw?
    private(set) var sweptCount=0
    private(set) var plowCargo:[DockSantaDelivery.Drop]=[]
    private(set) var doorUntil:CGFloat=0
    private(set) var nextCycle=0
    private(set) var firstPickupAge:CGFloat?
    private(set) var lastOuting:CGFloat?
    private(set) var sides=Set<Int>()
    var outside:Bool {walk != nil}
    private var clockTicks=0
    private var nextOuting:CGFloat=0
    private var rng:UInt64
    init(seed:UInt64) {rng=seed}

    mutating func advance(to now:CGFloat, delivery:DockSantaDelivery, home:CGFloat, canLeave:Bool=true) {
        guard delivery.width>200,now>=0 else {return}
        let targetTick=Int(floor(now*10+0.000001))
        while clockTicks<targetTick {
            clockTicks+=1
            let time=CGFloat(clockTicks)/10
            let cycleStart=DockSantaDelivery.firstFlight+CGFloat(nextCycle)*DockSantaDelivery.interval
            if time>=cycleStart {
                pending.append(contentsOf:delivery.drops(cycle:nextCycle).sorted {$0.landedAt<$1.landedAt})
                nextCycle+=1
            }
            step(at:time,home:home,width:delivery.width,canLeave:canLeave)
        }
    }

    private var hasSpareGift:Bool {pending.indices.contains(Self.groundReserve)}
    private func canTake(at time:CGFloat) -> Bool {
        hasSpareGift && pending[Self.groundReserve].landedAt<=time
    }

    private mutating func beginPickup(_ drop:DockSantaDelivery.Drop, at now:CGFloat) {
        let release=now+Self.handTime
        let first=held==nil
        let flight:CGFloat=0.86+CGFloat(layers.count)*0.025
        toss = .init(drop:drop,born:now,release:release,ends:release+(first ? 0.28 : flight),pickupOnly:first)
    }

    private mutating func step(at now:CGFloat,home:CGFloat,width:CGFloat,canLeave:Bool) {
        if let toss,now>=toss.ends {
            if toss.pickupOnly {held=toss.drop}
            else {layers.append(UInt8(toss.drop.style))}
            self.toss=nil
        }

        if var walk {
            // Every action takes place at walking speed. The rear claw carries the whole stack off-screen.
            if let next=walk.pickups.first,now>=next.time {
                walk.pickups.removeFirst()
                if toss==nil,canTake(at:now),let i=pending.firstIndex(where:{$0.id==next.drop.id}) {
                    let item=pending.remove(at:i)
                    if firstPickupAge==nil {firstPickupAge=now-item.landedAt}
                    beginPickup(item,at:now)
                }
            }
            if now>=walk.ends {
                carriedOffCount += layers.count + (held == nil ? 0 : 1) + (toss == nil ? 0 : 1)
                layers.removeAll(keepingCapacity:true)
                held=nil;self.toss=nil;self.walk=nil
            } else {self.walk=walk}
            return
        }

        guard canLeave,now+0.000001>=nextOuting,canTake(at:now),pending.indices.contains(5),
              pending[5].landedAt+Self.minimumRest<=now else {return}
        let eligible=pending.prefix(280).filter {$0.landedAt+Self.minimumRest<=now}
        let hasLeft=eligible.contains {$0.fraction<home}
        let hasRight=eligible.contains {$0.fraction>=home}
        guard hasLeft || hasRight else {return}
        rng = rng &* 2862933555777941757 &+ 3037000493
        let side=hasLeft && hasRight ? ((rng>>61)&1==0 ? -1 : 1) : (hasLeft ? -1 : 1)
        let end=side<0 ? -53/width : 1+53/width
        let duration=max(12,abs(end-home)*width/max(28,width*0.021))
        let candidates=eligible.filter {($0.fraction-home)*CGFloat(side)>0}
            .sorted { side<0 ? $0.fraction>$1.fraction : $0.fraction<$1.fraction }
        var pickups:[Pickup]=[]
        for parcel in candidates {
            // The leading claw reaches a parcel a few points before the body crosses it.
            let reaching=(parcel.fraction-home-CGFloat(side)*13/width)/(end-home)*duration
            guard reaching>=Self.reachTime,reaching<=duration-2.7,
                  reaching+now-(pickups.last?.time ?? -1000)>=2.25 else {continue}
            pickups.append(.init(drop:parcel,time:now+reaching))
            if pickups.count>=Self.outingLimit {break}
        }
        guard !pickups.isEmpty else {return}
        sides.insert(side);doorUntil=now+0.65
        lastOuting=now;nextOuting=now+Self.outingInterval
        walk = .init(from:home,to:end,born:now,ends:now+duration,side:side,pickups:pickups)
    }

    mutating func sweep(from:CGFloat,to:CGFloat,at now:CGFloat,reach:CGFloat) {
        guard abs(to-from)>0.000001,canTake(at:now) else {return}
        let lower=min(from,to)-reach, upper=max(from,to)+reach
        let reserved=Set(walk?.pickups.map { $0.drop.id } ?? [])
        var i=0
        while i<pending.count && pending.indices.contains(Self.maturePlowReserve) &&
              pending[Self.maturePlowReserve].landedAt+Self.minimumRest<=now &&
              pending[i].landedAt+Self.minimumRest<=now && canTake(at:now) {
            let item=pending[i]
            if item.fraction>=lower,item.fraction<=upper,!reserved.contains(item.id) {
                pending.remove(at:i)
                sweptCount+=1
                plowCargo.append(item)
                if plowCargo.count>5 {plowCargo.removeFirst()}
            } else {i+=1}
        }
    }

    mutating func emptyPlowCargo() {plowCargo.removeAll(keepingCapacity:true)}
}

struct DockWinterModel {
    static let truckHeight: CGFloat = 24
    static let threshold = truckHeight * 0.56
    static let meanThreshold:CGFloat=7.8
    enum Pass: Equatable { case gathering, plowing, settling }
    private(set) var banks=Array(repeating:CGFloat(0),count:58)
    private(set) var pass: Pass = .gathering
    private(set) var truck: CGFloat = 0
    private(set) var ball = PlowSnowball()
    private(set) var leftToRight=true
    private(set) var stage: CGFloat=0
    private(set) var clock: CGFloat=0
    private var routeWidth:CGFloat=520
    private enum SleighRun { case loop, lead }
    private var sleighRun: SleighRun?
    private(set) var sleighElapsed: CGFloat=0
    static let startDelay: CGFloat=5.0
    static let clearance: CGFloat=154
    // At 86% scale the sleigh's tail reaches 70 pt behind its center.
    // Include the plow blade and rolling snow (~59 pt) and a safety cushion.
    static let requiredGap: CGFloat=146
    var maxSnow: CGFloat { banks.max() ?? 0 }
    var meanSnow: CGFloat { banks.reduce(0,+)/CGFloat(banks.count) }
    var plowDuration: CGFloat { WinterMotion.duration(distance:routeWidth,minimum:9.2) }
    var sleighDuration: CGFloat { WinterMotion.duration(distance:max(0,routeWidth-Self.clearance)*2,minimum:19.1) }
    var leadDuration: CGFloat { WinterMotion.duration(distance:max(0,routeWidth-Self.clearance),minimum:3.9) }
    var sleighLeads: Bool { sleighRun == .lead }
    var sleighProgress: CGFloat? {
        guard let sleighRun else { return nil }
        let duration=sleighRun == .lead ? leadDuration : sleighDuration
        return sleighElapsed<duration ? sleighElapsed/duration : nil
    }
    var convoyGap: CGFloat? {
        guard sleighLeads,let progress=sleighProgress else { return nil }
        let fromOrigin=Self.clearance/2+max(0,routeWidth-Self.clearance)*progress
        return fromOrigin-(leftToRight ? truck : 1-truck)*routeWidth
    }
    var roadOccupied: Bool { sleighRun != nil || pass != .gathering }
    var truckInLane: Bool { pass == .plowing }
    func surface(at fraction: CGFloat) -> CGFloat {
        guard (0...1).contains(fraction) else { return 0 }
        return banks[min(banks.count-1,Int(fraction*CGFloat(banks.count)))]
    }
    @discardableResult
    mutating func relaySweep(from:CGFloat,to:CGFloat) -> CGFloat {
        guard pass == .gathering else {return 0}
        let end=banks.count-1
        func bin(_ u:CGFloat)->Int {min(end,max(0,Int(u*CGFloat(end))))}
        let a=bin(from),b=bin(to)
        var removed:CGFloat=0
        for i in min(a,b)...max(a,b) {
            removed+=max(0,banks[i]-0.18)
            banks[i]=min(banks[i],0.18)
        }
        return removed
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

    mutating func step(_ dt: CGFloat, snowfall: CGFloat=1, naturalDrift:CGFloat=1, pathWidth:CGFloat=520,reserveRoad:Bool=false) {
        routeWidth=max(180,pathWidth)
        clock+=dt
        if sleighRun != nil { sleighElapsed+=dt }
        if !reserveRoad || roadOccupied { stage+=dt }
        let snowReady=maxSnow > Self.threshold && meanSnow>=Self.meanThreshold
        switch pass {
        case .gathering:
            for i in banks.indices {
                let drift=max(0,sin(CGFloat(i)*0.26+clock*0.19))
                banks[i]=min(23,banks[i]+dt*snowfall*naturalDrift*(0.39+drift*0.86))
            }
            if !reserveRoad, sleighRun==nil, stage>=0.6 {
                sleighRun=snowReady ? .lead : .loop
                sleighElapsed=0
                truck=leftToRight ? 0 : 1
            }
            if sleighRun == .loop && sleighProgress==nil {
                sleighRun=nil;stage=0
            } else if sleighRun == .lead, sleighElapsed>=Self.startDelay {
                if snowReady && (convoyGap.map { $0>=Self.requiredGap } ?? true) {
                    stage=0
                    ball=PlowSnowball()
                    pass = .plowing
                } else if !snowReady && sleighProgress==nil {
                    // Hand-shoveling may remove enough snow while the sleigh is out.
                    sleighRun=nil;stage=0
                }
            }
        case .plowing:
            let last=truck
            let oldProgress=leftToRight ? truck : 1-truck
            let safeAdvance=convoyGap.map { max(0,($0-Self.requiredGap)/routeWidth) } ?? 1
            let p=min(1,oldProgress+min(dt/plowDuration,safeAdvance))
            truck=leftToRight ? p : 1-p
            let a=max(0,min(banks.count-1,Int(min(last,truck)*CGFloat(banks.count-1))))
            let b=max(0,min(banks.count-1,Int(ceil(max(last,truck)*CGFloat(banks.count-1)))))
            var removed:CGFloat=0
            for i in a...b {
                removed+=max(0,banks[i]-0.18)
                banks[i]=min(banks[i],0.18)
            }
            ball.roll(swept:removed*0.55,distance:abs(last-truck)*routeWidth,dt:dt)
            if p>=1 {
                ball=PlowSnowball()
                stage=0
                pass = .settling
            }
        case .settling:
            if stage>0.22 {
                leftToRight.toggle()
                sleighRun=nil
                stage=0
                pass = .gathering
            }
        }
    }
}

final class DockGiftTowerView:NSView {
    weak var scene:DockWinterView?
    var sceneOffset:CGFloat=0
    private var clip:CGPath?
    private var previousProtected:[CGRect]=[]
    private var clipFrame=CGRect.null
    override var isOpaque:Bool {false}

    func protect(_ windows:[CGRect],frame:CGRect) {
        let relevant=windows.filter {$0.intersects(frame)}
        guard relevant != previousProtected || frame != clipFrame else {return}
        previousProtected=relevant;clipFrame=frame
        clip=WindowLedges.airborneMask(size:frame.size,origin:frame.origin,appWindows:relevant)
        needsDisplay=true
    }

    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        guard let scene,let g=NSGraphicsContext.current?.cgContext else {return}
        g.saveGState();defer {g.restoreGState()}
        if let clip {
            guard !clip.isEmpty else {return}
            g.addPath(clip);g.clip()
        }
        let transform=NSAffineTransform()
        transform.translateX(by:0,yBy:-sceneOffset)
        transform.concat()
        scene.paintGiftTower(from:sceneOffset,through:sceneOffset+bounds.height)
    }
}

final class DockWinterView: NSView {
    enum Building: CaseIterable {
        case rock, moai, pineapple, krab, bucket, dome, boatingSchool
    }
    static let buildings = Building.allCases
    static func buildingCenters(left: CGFloat, span: CGFloat) -> [CGFloat] {
        [0.10, 0.225, 0.35, 0.49, 0.625, 0.72, 0.81].map { left+span*$0 }
    }
    static let dogCount=3
    private(set) var model=DockWinterModel()
    private var neighbors=DockNeighborhood()
    private(set) var commerce=DockCommerce()
    private(set) var patrick=DockPatrick()
    private(set) var giftCollector=DockGiftCollector(seed:UInt64.random(in:1...UInt64.max))
    private var visibleGroundGifts:[DockSantaDelivery.Drop]=[]
    private var giftDisplayTick:CGFloat = -1
    var streetActors: Set<DockResident> { neighbors.actors.union(commerce.actors) }
    static func mailboxCenter(width: CGFloat) -> CGFloat {
        let xs=buildingCenters(left:trafficInset,span:width-2*trafficInset)
        return xs[0]+(xs[1]-xs[0])*0.61
    }
    var commerceLayout: DockCommerce.Layout {
        .init(width:bounds.width,shop:sceneBuildingCenters[3],mailbox:Self.mailboxCenter(width:bounds.width))
    }
    static func shopScale(_ usual: CGFloat) -> CGFloat { usual*1.28 }
    private var relayQueue: [DockPlowLaunch] = []
    private var relay: DockPlowRelay?
    private var relayPaint: (x:CGFloat,direction:CGFloat,ball:PlowSnowball)?
    private var lastRelayX: CGFloat?
    private var relayFrame = CGRect.null
    var relayOccupied: Bool { relay != nil }
    var waitingForRelay: Bool { !relayQueue.isEmpty }
    var relayDockX: CGFloat? { relayPaint?.x }
    var relayDockBall: PlowSnowball? { relayPaint?.ball }
    func enqueueRelay(_ launch:DockPlowLaunch,in frame:CGRect) {
        guard DockPlowLaunch.canLand(from:launch.point,on:frame),
              relay?.launch.window != launch.window,
              !relayQueue.contains(where:{$0.window==launch.window}) else {return}
        setRelayFrame(frame)
        relayQueue.append(launch)
    }
    func setRelayFrame(_ frame:CGRect) {
        if frame != relayFrame {
            relayQueue.removeAll();relay=nil;relayPaint=nil;lastRelayX=nil
            relayFrame=frame
        }
    }
    func cancelRelay() {
        relayQueue.removeAll();relay=nil;relayPaint=nil;lastRelayX=nil
    }
    func retainRelayWindows(_ active:Set<UInt32>) {
        // If a window is closed before clearance, its queued vehicle goes away.
        relayQueue.removeAll { !active.contains($0.window) }
    }
    func airborneRelay(at now:Double)->[DockPlowLaunch] {
        var result=relayQueue
        if let relay {
            let sample=relay.sample(at:now)
            if !sample.onDock {result.append(.init(window:relay.launch.window,point:sample.point,direction:relay.launch.direction,ball:relay.launch.ball))}
        }
        return result
    }
    private func advanceRelay(at time:Double,dt:CGFloat,clear:Bool) {
        if relay==nil && clear && !relayQueue.isEmpty {
            relay=DockPlowRelay(launch:relayQueue.removeFirst(),frame:relayFrame,began:time)
        }
        guard let relay else {return}
        let sample=relay.sample(at:time)
        guard sample.onDock else {return}
        let x=sample.point.x-relayFrame.minX
        let width=bounds.width
        guard width>0 else {cancelRelay();return}
        let direction=relay.launch.direction
        let old=lastRelayX ?? (relay.launch.point.x-relayFrame.minX)
        let removed=model.relaySweep(from:old/width,to:x/width)
        var ball=relayPaint?.ball ?? relay.launch.ball
        ball.roll(swept:removed*0.55,distance:abs(x-old),dt:lastRelayX==nil ? 0:dt)
        // The blade sweeps only the distance actually travelled, never the rail behind its landing point.
        leafLitter.scoop(from:old/width,to:x/width,reach:0.45/width)
        giftCollector.sweep(from:(old+direction*13)/width,to:(x+direction*13)/width,
                            at:weatherTime,reach:9/width)
        lastRelayX=x
        relayPaint=(x,direction,ball)
        if sample.done {
            self.relay=nil;relayPaint=nil;lastRelayX=nil;leafLitter.finishPass()
            giftCollector.emptyPlowCargo()
        }
    }

    private var last: Double?
    private var nextDockPaint: Double?
    private var weatherStart: Double?
    private(set) var weatherTime: CGFloat=0
    private(set) var leafLitter=DockLeafLitter()
    private let sandySeed=UInt64.random(in:0...UInt64.max)
    private var sandyCycle=0
    private var sandyCycleStart: CGFloat=0
    private var sandyLastPickup: CGFloat = -10
    private(set) var sandyLeaf: (leaf:DockWeather.GroundLeaf,born:CGFloat)?
    private var sandyRoute: DockSandyRoute {
        .init(width:bounds.width,home:sceneBuildingCenters[5],seed:sandySeed)
    }
    private var sandyPose: DockSandyRoute.Pose {
        sandyRoute.pose(cycle:sandyCycle,elapsed:weatherTime-sandyCycleStart)
    }
    private var sandyBuildingScale: CGFloat { min(0.90,max(0.32,(bounds.width-2*Self.trafficInset)*0.09/67)) }
    private var sandySpriteScale: CGFloat { min(0.84,max(0.59,sandyBuildingScale)) }

    private func sandyVehicleClearance(at x: CGFloat) -> CGFloat {
        let w=bounds.width,inset=Self.trafficInset,span=max(0,w-2*inset)
        var lift: CGFloat=0
        func avoid(_ vehicle: CGFloat, radius: CGFloat) {
            let f=max(0,min(1,(radius-abs(x-vehicle))/33))
            lift=max(lift,43*f*f*(3-2*f))
        }
        if model.truckInLane { avoid(inset+model.truck*span,radius:71) }
        if let relayPaint { avoid(relayPaint.x,radius:66) }
        if let progress=model.sleighProgress {
            let forward=model.sleighLeads ? model.leftToRight : sin(progress*2*CGFloat.pi)>=0
            let wave: CGFloat=model.sleighLeads ? (forward ? progress : 1-progress)
                : (progress<=0.5 ? progress*2 : (1-progress)*2)
            let center=inset+DockWinterModel.clearance*0.5+(span-DockWinterModel.clearance)*wave
            avoid(center,radius:94)
        }
        return lift
    }

    private func sandyPickup() {
        guard weatherTime-sandyLastPickup>=DockSandyRoute.pickupGap,bounds.width>120 else { return }
        let p=sandyPose
        guard p.walks,sandyVehicleClearance(at:p.x)<3 else { return }
        let nozzle=p.x+p.facing*27*sandySpriteScale
        if let leaf=leafLitter.vacuum(near:nozzle/bounds.width,reach:13/bounds.width) {
            sandyLastPickup=weatherTime
            sandyLeaf=(leaf,weatherTime)
        }
    }
    private struct FallingGrain {
        var x:CGFloat
        var y:CGFloat
        var speed:CGFloat
        var radius:CGFloat
        var drift:CGFloat
    }
    private let ground=DockWinterLayout.base
    private static let trafficInset:CGFloat=54
    var sceneBuildingCenters: [CGFloat] { Self.buildingCenters(left:Self.trafficInset,span:bounds.width-2*Self.trafficInset) }
    private var santaDelivery:DockSantaDelivery { .init(width:bounds.width,height:bounds.height,ground:ground) }
    private var giftHome:CGFloat { sceneBuildingCenters[DockResident.crab.home] }
    private func giftGround(_ x:CGFloat) -> CGFloat {ground+1.6+model.surface(at:x/max(1,bounds.width))*0.85}
    var giftCollectorScale:CGFloat { min(1.10,max(0.62,(bounds.width-2*Self.trafficInset)*0.09/67*1.22)) }
    var giftTowerX:CGFloat? { giftCollector.walk.map { giftStackAnchor($0,at:weatherTime).x } }
    var giftTowerTop:CGFloat {
        guard let walk=giftCollector.walk,giftCollector.held != nil else {return 0}
        return giftStackAnchor(walk,at:weatherTime).y+CGFloat(giftCollector.layers.count)*DockGiftCollector.layerHeight+13
    }
    var giftUpperTop:CGFloat {
        guard let walk=giftCollector.walk,giftCollector.toss != nil else {return giftTowerTop}
        let floor=giftGround(walk.fraction(at:weatherTime)*bounds.width)
        return max(giftTowerTop+49,floor+82)
    }
    private let powderInset:CGFloat=0
    private var falling: [FallingGrain] = []
    var omitAirborneGrainsInFixture=false
    private var cachedSceneryWidth: CGFloat = -1
    private var cachedMeltWidth: CGFloat = -1
    private var cachedMeltHem: CGPath?
    private var cachedMeltShine: CGPath?
    private var cachedMeltThreads: [DockWinterLayout.MeltThread]=[]
    private var cachedPeaks: [SnowPeak] = []
    private var cachedReef: [ReefPatch] = []
    private var cachedTrees: [FestiveTree] = []
    private var cachedSnowmen: [FestiveSnowman] = []

    private var foregroundWindows: [CGRect] = []
    private var snowClip: CGPath?
    func protectWindows(_ windows: [CGRect], frame: CGRect) {
        let relevant=windows.filter { $0.intersects(frame) }
        guard relevant != foregroundWindows || lastClipFrame != frame else { return }
        foregroundWindows=relevant
        lastClipFrame=frame
        snowClip=WindowLedges.airborneMask(size:frame.size,origin:frame.origin,appWindows:relevant)
        needsDisplay=true
    }
    private var lastClipFrame = CGRect.null
    private var sweepFlash: (x:CGFloat,born:CGFloat,direction:CGFloat)?
    override var isOpaque: Bool { false }

    func advance(at time: Double, density: Int, date: Date = Date()) {
        let dt=CGFloat(max(0,min(0.075,last.map{time-$0} ?? 0)))
        let first=last==nil
        last=time
        if weatherStart==nil { weatherStart=time }
        let lastWeather=weatherTime
        weatherTime=CGFloat(max(0,time-(weatherStart ?? time)))
        let sweptBefore=giftCollector.sweptCount
        if bounds.width>200 {
            giftCollector.advance(to:weatherTime,delivery:santaDelivery,home:giftHome/bounds.width,
                                  canLeave:!neighbors.actors.contains(.crab))
        }
        leafLitter.add(DockWeather.landings(after:max(lastWeather,weatherTime-2),through:weatherTime))
        let route=sandyRoute
        while weatherTime-sandyCycleStart>=route.duration(sandyCycle) {
            sandyCycleStart+=route.duration(sandyCycle)
            sandyCycle+=1
        }
        let previousPass=model.pass, previousTruck=model.truck
        var sceneActors: Set<DockResident> = [.star,.gary,.sandy]
        if giftCollector.outside || weatherTime>=DockGiftCollector.minimumRest-70 {sceneActors.insert(.crab)}
        let reserved=relayOccupied || waitingForRelay
        let traffic=model.roadOccupied || relayOccupied
        let clearing=patrick.wantsRoad || patrick.onRoad || reserved
        let shoppers=commerce.step(dt,layout:commerceLayout,date:date,elapsed:weatherTime,vehicle:traffic,
                                   avoid:neighbors.actors.union([.star,.sandy]),pauseAdmissions:clearing)
        let people=neighbors.step(dt,centers:sceneBuildingCenters,width:bounds.width,
                                  vehicle:traffic,avoid:commerce.actors.union(sceneActors),pauseAdmissions:clearing)
        let safe = !traffic && commerce.actors.isEmpty && neighbors.actors.isEmpty
        if bounds.width>=240 {
            let centers=sceneBuildingCenters
            patrick.step(dt,distance:centers[3]-patrickSidewalk(centers[0],width:bounds.width),roadClear:safe && !reserved)
        }
        advanceRelay(at:time,dt:dt,clear:safe && !patrick.onRoad)
        model.step(dt,snowfall:CGFloat(density)/150,naturalDrift:0.35,pathWidth:bounds.width-Self.trafficInset*2,
                   reserveRoad:reserved || relayOccupied || people || shoppers || patrick.onRoad || (patrick.wantsRoad && !model.roadOccupied))
        if bounds.width>2*Self.trafficInset, model.truckInLane || previousPass == .plowing {
            let direction: CGFloat=model.leftToRight ? 1 : -1
            let route=bounds.width-2*Self.trafficInset
            let old=model.truckInLane && previousPass != .plowing ? model.truck : previousTruck
            let origin=Self.trafficInset+direction*19
            leafLitter.scoop(from:(origin+old*route)/bounds.width,to:(origin+model.truck*route)/bounds.width,
                             reach:15/bounds.width)
            giftCollector.sweep(from:(origin+old*route)/bounds.width,to:(origin+model.truck*route)/bounds.width,
                                at:weatherTime,reach:12/bounds.width)
        }
        if previousPass == .plowing && model.pass == .settling {
            leafLitter.finishPass()
            giftCollector.emptyPlowCargo()
        }
        let paintTick=floor(weatherTime*5)
        if bounds.width>200 && (paintTick != giftDisplayTick || sweptBefore != giftCollector.sweptCount) {
            giftDisplayTick=paintTick
            let slots=max(20,min(78,Int(bounds.width/12)))
            var visible=Array<DockSantaDelivery.Drop?>(repeating:nil,count:slots)
            for parcel in giftCollector.pending.suffix(420) where weatherTime>=parcel.landedAt+0.38 {
                let slot=min(slots-1,max(0,Int(parcel.fraction*CGFloat(slots))))
                visible[slot]=parcel
            }
            // Keep the exact parcels this walk is reaching for visible above overlapping drops.
            for pickup in giftCollector.walk?.pickups ?? [] {
                let parcel=pickup.drop
                let slot=min(slots-1,max(0,Int(parcel.fraction*CGFloat(slots))))
                visible[slot]=parcel
            }
            visibleGroundGifts=visible.compactMap {$0}
        }
        if let pick=sandyLeaf,weatherTime-pick.born>=DockSandyRoute.flightTime { sandyLeaf=nil }
        sandyPickup()
        let span=bounds.width-powderInset*2
        if span>180 {
            let n=max(16,min(65,Int(CGFloat(density)*0.26)))
            func grain(atTop:Bool) -> FallingGrain {
                FallingGrain(x:.random(in:0...span),y:atTop ? ground + .random(in:38...83) : ground + .random(in:-18...81),
                             speed:.random(in:25...74),radius:.random(in:0.68...1.65),drift:.random(in:-11...11))
            }
            while falling.count<n { falling.append(grain(atTop:!first)) }
            if falling.count>n { falling.removeLast(falling.count-n) }
            for i in falling.indices {
                var f=falling[i]
                let drift=DockWeather.snowDrift(at:weatherTime,x:f.x/span,radius:f.radius)
                f.x+=(f.drift+drift)*dt
                f.y-=f.speed*dt
                let u=f.x/span
                if f.x<0 || f.x>span || f.y<ground-SnowProfile.lowerAtCorner(f.x,width:span,radius:DockWinterLayout.corner)+model.surface(at:u) {
                    if (0...1).contains(u) { model.deposit(fraction:u,amount:0.55+f.radius*0.33) }
                    f=grain(atTop:true)
                }
                falling[i]=f
            }
        }
        // Keep state and animation timing at full fidelity even when covered,
        // but don't ask the compositor to paint invisible frames.
        let fullyCovered=snowClip?.isEmpty == true
        if !fullyCovered, nextDockPaint.map({ time+0.0001 >= $0 }) ?? true {
            let interval=1.0/24.0
            nextDockPaint=max(time-interval,nextDockPaint ?? time)+interval
            needsDisplay=true
        } else if fullyCovered { nextDockPaint=nil }
    }

    func sweep(from: CGPoint,to: CGPoint,shovel: Bool) {
        let dx=to.x-from.x
        guard abs(dx)>2,min(from.y,to.y)<ground+3,max(from.y,to.y)>ground-26,bounds.width>100 else { return }
        let removed=model.sweep(fraction:(to.x-powderInset)/(bounds.width-2*powderInset),direction:dx,shovel:shovel)
        if removed>0.3 { sweepFlash=(to.x,model.clock,dx>=0 ? 1 : -1) }
    }

    private let ink=NSColor(srgbRed:0.12,green:0.19,blue:0.32,alpha:1)
    private let snow=NSColor(srgbRed:0.91,green:0.97,blue:1,alpha:1)
    private let frost=NSColor(srgbRed:0.66,green:0.83,blue:0.96,alpha:1)
    private let red=NSColor(srgbRed:0.83,green:0.20,blue:0.31,alpha:1)
    private let gold=NSColor(srgbRed:1,green:0.76,blue:0.40,alpha:1)
    private lazy var driftPaint=NSGradient(
        starting:NSColor(srgbRed:0.68,green:0.85,blue:0.97,alpha:0.14),ending:snow)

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
    private func pose(_ x:CGFloat,_ y:CGFloat,_ sx:CGFloat=1,_ sy:CGFloat=1,angle:CGFloat=0,_ work:()->Void) {
        NSGraphicsContext.saveGraphicsState()
        let t=NSAffineTransform()
        t.transformStruct=NSAffineTransformStruct(m11:sx,m12:0,m21:0,m22:sy,tX:x,tY:y)
        t.concat()
        if abs(angle)>0.001 {
            let hinge=NSAffineTransform()
            hinge.rotate(byDegrees:angle)
            hinge.concat()
        }
        work()
        NSGraphicsContext.restoreGraphicsState()
    }

    struct SmokeParcel {
        let x: CGFloat
        let y: CGFloat
        let radius: CGFloat
        let opacity: CGFloat
    }

    // Samples along a continuously emitted plume. At any height the turbulence
    // follows an earlier emission time, so bends move up, rather than polling in place.
    static let chimneyRise: CGFloat=63
    static func smokeTrail(at seconds: CGFloat) -> [SmokeParcel] {
        (0...53).map { i in
            let u=CGFloat(i)/53
            let age=u*6.8
            let phase=seconds-age
            let distance=chimneyRise*(u*0.90+u*u*0.10)
            let bend=u*(13+8*sin(phase*1.26+u*2.1))+u*u*6*sin(phase*2.0)
            let spread=1.55+u*6.0+u*u*2.1+(0.52+u)*sin(phase*2.2)*u
            let alpha: CGFloat=0.30*(1-pow(u,1.14))*(0.84+0.16*sin(phase*3+0.8))
            return SmokeParcel(x:bend,y:distance,radius:spread,opacity:alpha)
        }
    }

    private static let smokeTexture: CGImage? = {
        let n=72, colorSpace=CGColorSpace(name:CGColorSpace.sRGB)!
        guard let g=CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,space:colorSpace,
                              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient=CGGradient(colorsSpace:colorSpace,colors:[
                CGColor(red:0.90,green:0.92,blue:0.95,alpha:1),
                CGColor(red:0.84,green:0.87,blue:0.92,alpha:0.55),
                CGColor(red:0.79,green:0.84,blue:0.91,alpha:0.12),
                CGColor(red:0.79,green:0.84,blue:0.91,alpha:0)
              ] as CFArray,locations:[0,0.43,0.75,1])
        else { return nil }
        let center=CGPoint(x:n/2,y:n/2)
        g.drawRadialGradient(gradient,startCenter:center,startRadius:0,endCenter:center,endRadius:CGFloat(n)/2,options:[])
        return g.makeImage()
    }()

    private func chimneySmoke(anchor: CGPoint=CGPoint(x:16.5,y:50),
                              rise: CGFloat=1, spread: CGFloat=1, phase: CGFloat=0, wind: CGFloat=0) {
        guard let g=NSGraphicsContext.current?.cgContext,let texture=Self.smokeTexture else { return }
        let time=model.clock+phase
        let trail=Self.smokeTrail(at:time)
        g.saveGState()
        g.interpolationQuality = .medium
        for (i,parcel) in trail.enumerated().reversed() {
            let carried=wind*24*pow(parcel.y/Self.chimneyRise,1.3)
            let x=anchor.x+(parcel.x*(1-abs(wind)*0.62)+carried)*spread,y=anchor.y+parcel.y*rise
            let rx=parcel.radius*spread,ry=max(1.75,parcel.radius*0.73)*min(1,rise+0.20)
            if i>13 {
                let age=CGFloat(i)/53
                let shear=sin(time*1.95-age*5+0.7)*rx*0.43
                g.setAlpha(parcel.opacity*0.32)
                g.draw(texture,in:CGRect(x:x-rx*1.12+shear,y:y-ry*0.77,width:rx*2.24,height:ry*1.54))
            }
            g.setAlpha(parcel.opacity)
            g.draw(texture,in:CGRect(x:x-rx,y:y-ry,width:rx*2,height:ry*2))
        }
        g.restoreGState()
    }

    private func seaBuilding(_ building: Building, opening: CGFloat, wind: CGFloat) {
        func c(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed:CGFloat((hex >> 16) & 255)/255,
                    green:CGFloat((hex >> 8) & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1)
        }
        func path(_ coords: [(CGFloat, CGFloat)], _ tint: NSColor, _ weight: CGFloat) {
            line(coords.map { CGPoint(x:$0.0,y:$0.1) },tint,weight)
        }
        func fill(_ coords: [(CGFloat, CGFloat)], _ tint: NSColor) {
            poly(coords.map { CGPoint(x:$0.0,y:$0.1) },tint)
        }
        func drifts(_ coords: [(CGFloat, CGFloat)]) {
            path(coords,frost,6)
            path(coords.map { ($0.0,$0.1+1.1) },snow,4.0)
            for (i,v) in coords.enumerated() where i%2 == 0 {
                fill([(v.0-1.7,v.1),(v.0+1.7,v.1),(v.0+0.35,v.1-CGFloat(5+i%3))],frost)
            }
        }
        func lights(_ coords: [(CGFloat,CGFloat)]) {
            let bulbs=[gold,c(0xff625c),c(0x77edbf),c(0x74bdfd)]
            path(coords,c(0x37464c),0.6)
            for (i,v) in coords.enumerated() {
                let b=bulbs[i%bulbs.count]
                oval(v.0-2.6,v.1-2.6,5.2,5.2,b.withAlphaComponent(0.25))
                oval(v.0-1.4,v.1-1.4,2.8,2.8,b)
                oval(v.0-0.75,v.1+0.16,1,1,snow)
            }
        }
        func pane(_ x: CGFloat,_ y: CGFloat,_ size: CGFloat) {
            oval(x-size/2-1.2,y-size/2-1.2,size+2.4,size+2.4,ink)
            oval(x-size/2,y-size/2,size,size,gold)
            path([(x-size/2,y),(x+size/2,y)],c(0xaf6036),0.8)
            path([(x,y-size/2),(x,y+size/2)],c(0xaf6036),0.8)
        }
        func door(_ width: CGFloat = 12) {
            box(-width/2,2,width,17,width/2.6,ink)
            box(-width/2+1.3,3,width-2.6,14,width/3.4,c(0x36668b))
            oval(-2.8,12,5.6,5.6,c(0x429068))
            oval(-1.35,13.35,2.7,2.7,ink)
            oval(-1.4,11.8,2.8,1.5,red)
            oval(width/2-3.8,7,1.6,1.6,gold)
        }
        oval(-31,-1.5,62,6,ink.withAlphaComponent(0.22))
        switch building {
        case .rock:
            oval(-27,1,54,31,ink); oval(-25,3,50,28,c(0x81606f))
            oval(-20,11,15,11,c(0x99787e)); oval(10,6,11,5,c(0x654656))
            path([(0,28),(0,39),(-8,37),(8,37)],gold,1.5)
            drifts([(-22,22),(-17,28),(-8,31),(1,32),(10,30),(18,27),(23,22)])
            lights([(-21,19),(-14,17),(-7,15),(1,14),(8,15),(15,17),(22,19)])
        case .moai:
            chimneySmoke(anchor:CGPoint(x:7.0,y:70),rise:0.85,spread:0.92,phase:0.87,wind:wind)
            box(3.6,61.0,6.8,9.4,1.1,ink)
            box(4.4,61.3,5.2,8.6,1.0,c(0x5e849e))
            box(2.9,68.3,8.2,2.4,1.0,snow)
            fill([(-20,2),(-17,38),(-14,62),(13,64),(18,41),(21,2)],ink)
            fill([(-18,3),(-15,37),(-12,61),(12,62),(16,41),(19,3)],c(0x4e708e))
            box(-22,24,8,22,2,c(0x42607d)); box(14,24,8,22,2,c(0x42607d))
            fill([(-6,23),(-3,47),(2,48),(8,25),(4,21)],c(0x779bb2))
            pane(-10,40,8); pane(10,40,8)
            drifts([(-14,60),(-10,63),(-4,64),(4,63),(11,64),(14,60)])
            drifts([(-20,46),(-12,48),(-6,46),(2,47),(9,48),(16,47),(20,44)])
            lights([(-19,40),(-17,33),(-16,26),(-12,20),(-6,19),(1,18),(8,19),(14,22),(18,28),(19,36)])
            door()
        case .pineapple:
            for j in -3...3 {
                let a=CGFloat(j), tip=a*7.0, y=69-abs(a)*4
                fill([(-5+a,47),(tip-3,y-6),(tip,y),(tip+4,y-7),(5+a,47)],c(j%2==0 ? 0x328866 : 0x52ae65))
                path([(a*2,48),(tip,y-2)],c(0x73c080),0.8)
                if j%2==0 { drifts([(tip-2,y-3),(tip,y),(tip+2,y-3)]) }
            }
            oval(-24,3,48,51,ink); oval(-22,4,44,49,c(0xe18438))
            let g=NSGraphicsContext.current?.cgContext
            g?.saveGState();g?.addEllipse(in:CGRect(x:-21,y:6,width:42,height:45));g?.clip()
            for j in -4...4 {
                let x=CGFloat(j)*13
                path([(x-30,3),(x+28,55)],c(0x965633),0.95)
                path([(x+24,4),(x-30,53)],c(0x965633),0.95)
            }
            g?.restoreGState()
            path([(19,35),(26,36),(28,47)],ink,3.8)
            path([(19,36),(27,37),(28,47)],c(0x7eafc2),2)
            drifts([(-18,45),(-13,49),(-6,51),(2,52),(9,51),(16,49),(20,44)])
            lights([(-20,40),(-14,35),(-7,31),(0,29),(8,28),(15,29),(20,34)])
            lights([(-20,16),(-14,21),(-8,25),(1,28),(9,32),(16,37)])
            pane(-10,36,8); pane(11,22,7); door()
        case .krab:
            box(-29,2,58,29,6,ink); box(-27,3,54,27,5,c(0x9a5c49))
            oval(-29,21,58,28,ink); oval(-27,21,54,25,c(0x865141))
            path([(-25,14),(25,14)],c(0x713e37),0.75)
            for x in [-18.0,-9.0,9.0,18.0] { box(x-2.7,8,5.4,14,1.5,gold) }
            path([(-27,21),(-27,36),(-23,44),(-12,47),(1,47),(15,47),(23,43),(27,36),(27,20)],c(0xac754f),2)
            drifts([(-25,38),(-20,43),(-13,46),(-5,47),(3,47),(11,47),(18,45),(24,41)])
            path([(0,46),(0,58)],c(0x946449),1.6)
            fill([(0,57),(13,55),(0,51)],red)
            lights([(-24,33),(-18,29),(-12,27),(-5,26),(1,25),(8,26),(15,28),(22,32)])
            let warm=NSColor(srgbRed:1,green:0.58,blue:0.22,alpha:1)
            // Permanently open, with a warm lit interior and an unobstructed entrance.
            box(-11,1,22,26,7,ink)
            box(-9.5,2,19,23.4,6,c(0xe2a557))
            box(-8,2,16,21.5,5,c(0x563831))
            box(-6.7,6,13.4,14.6,4.1,c(0x8c543b))
            oval(-7.6,1,15.2,4.4,warm.withAlphaComponent(0.81))
            box(-7.0,8,14,3,0.8,c(0xb77550))
            pose(0,11,0.42,0.42) { miniatureBurger() }
            box(-18.5,30,37,7,2,c(0x62352e))
            drawLettering(DockLettering.restaurantPath, color: snow, width: 0.47)
        case .bucket:
            path([(-22,39),(-24,47),(-20,55),(-12,58),(11,58),(19,55),(24,47),(23,39)],ink,4)
            path([(-22,39),(-23,47),(-20,54),(-12,57),(11,57),(19,54),(23,47),(23,39)],c(0x9bb8ca),2)
            fill([(-23,40),(23,40),(17,3),(-16,3)],ink)
            fill([(-21,38),(21,38),(15,4),(-14,4)],c(0x617193))
            fill([(3,37),(17,37),(12,5),(3,5)],c(0x788db0))
            box(-24,37,48,5,2,c(0x8fa8c1))
            drifts([(-24,41),(-18,43),(-9,42),(-1,43),(8,42),(15,43),(22,42)])
            drifts([(-11,57),(-6,59),(0,59),(6,59),(11,57)])
            bucketHandleLights()
            lights([(-20,33),(-14,30),(-8,28),(0,27),(8,28),(14,30),(20,33)])
            door(10)
        case .dome:
            oval(-27,2,54,48,ink);oval(-25,3,50,46,c(0x468eaa))
            oval(-22,6,44,39,c(0x84bdc5))
            path([(1,8),(-2,28),(6,36)],c(0x80594a),3.8)
            path([(-1,21),(-9,29)],c(0x80594a),2)
            oval(-14,25,16,10,c(0x559d76));oval(-1,31,14,9,c(0x52996e))
            oval(-20,32,11,7,c(0xaae5e1).withAlphaComponent(0.70))
            box(-27,2,54,5,2,ink);box(-21,3,42,4,2,c(0xc8b893))
            drifts([(-23,32),(-19,40),(-12,46),(-5,49),(2,50),(9,48),(16,45),(22,40)])
            lights([(-22,25),(-15,19),(-8,15),(0,14),(8,15),(15,19),(22,25)])
        case .boatingSchool:
            // Snow-capped boarding school: boat-shaped hull, deckhouse, helm and flag.
            let hull: [(CGFloat, CGFloat)]=[(-33,26),(33,26),(28,12),(19,5),(-21,5),(-29,11)]
            fill(hull,ink)
            fill([(-31,24),(31,24),(26,12),(19,7),(-20,7),(-26,12)],c(0x4d8194))
            path([(-27,15),(-17,10),(17,10),(27,16)],c(0xf09c63),1.8)
            box(-20,25,38,20,4,ink)
            box(-18.4,23,34.8,20.1,3.4,c(0xd3a575))
            box(-16.1,26,30.2,15,3.0,c(0xeac38e))
            pane(-9,34,6.8);pane(8.5,34,6.8)
            drifts([(-20,42),(-13,44),(0,45),(11,44),(18,42)])
            drifts([(-32,24),(-22,25),(-15,24),(15,24),(23,25),(33,25)])
            path([(-9,45),(-9,58)],c(0x866f73),1.8)
            fill([(-8,58),(4,54),(-8,51)],c(0xf79855))
            oval(-8.7,55.4,2.9,3.4,snow)
            path([(18,35),(24,39),(24,48)],ink,4.8)
            path([(18,35),(24,39),(24,48)],c(0x799cba),2.85)
            oval(20.2,46.6,7.6,3.5,c(0xcbb5d5))
            oval(21.8,47.1,4.2,1.85,c(0x455c78))
            lights([(-26,21),(-15,20),(15,20),(26,21)])
            door(9)
        }
        if building == .rock { door(9) }
        if building == .dome { door(9) }
        if opening>0.001 && building != .krab {
            let w: CGFloat = [.pineapple,.moai].contains(building) ? 12 : 9
            box(-w/2,2,w,17,w/2.6,gold.withAlphaComponent(0.65*opening))
            box(-w/2+1.1,3,w-2.2,14,w/3.5,c(0x4c2e27))
            oval(-w/2+1,2,w*0.85,2.5,gold.withAlphaComponent(opening*0.65))
            let edge = -w/2+w*(1-min(1,opening)*0.93)
            fill([(-w/2,2),(edge,4),(edge,15),(-w/2,19)],c(0x416f91))
            oval(edge-1.4,8,1.1,1.1,gold)
        }
        oval(-29,0,19,4,frost); oval(-28,1.5,16,3.6,snow)
        oval(11,0,19,4,frost); oval(13,1.5,15,3.6,snow)
    }

    struct FestiveTree {
        let x: CGFloat
        let scale: CGFloat
        let family: Int  // shared family marks a deliberately planted cluster
    }

    static func festiveTrees(width: CGFloat) -> [FestiveTree] {
        guard width>200 else { return [] }
        let span=width-2*trafficInset
        let centers=buildingCenters(left:trafficInset,span:span)
        let unit=min(0.90,max(0.32,span*0.09/67))
        // Offset from the building shoulders, not from the center of empty gaps.
        let sites: [(Int,CGFloat,CGFloat,Int)] = [
            (0,-45,0.94,0),(0,-65,0.60,0),
            (1,38,0.72,1),(2,40,0.99,2),
            (4,39,0.76,3),(4,58,0.53,3),(4,74,0.64,3),
            (6,43,1.04,4),(6,124,0.62,5)
        ]
        var selected:[FestiveTree]=[]
        for (building,offset,size,family) in sites {
            let x=centers[building]+offset*unit
            let scale=unit*size
            let footprint=15*scale
            guard x-footprint>34,x+footprint<width-34,
                  !(width*0.45..<width*0.55).contains(x),
                  centers.allSatisfy({ abs(x-$0)>footprint+9*unit }),
                  DockCommerce.homes(width:width).allSatisfy({ abs(x-$0.x)>footprint+13*min(1,max(0.31,width/1050)) }),
                  selected.allSatisfy({ abs($0.x-x)>5*($0.scale+scale) }) else { continue }
            selected.append(FestiveTree(x:x,scale:scale,family:family))
        }
        return selected
    }

    struct SnowPeak {
        let x: CGFloat
        let width: CGFloat
        let height: CGFloat
        let ridge: CGFloat
    }

    private static func sceneryFootprints(width: CGFloat, centers: [CGFloat], houseScale: CGFloat,
                                          building: CGFloat, mailbox: CGFloat, tree: CGFloat, snowman: CGFloat)
        -> [(CGFloat,CGFloat)] {
        var result: [(CGFloat,CGFloat)] = []
        for (index,x) in centers.enumerated() {
            let scale = index==3 ? shopScale(houseScale) : houseScale
            result.append((x,building*scale))
        }
        let houseUnit: CGFloat = min(1,max(0.31,width/1050))
        result.append((mailboxCenter(width:width),mailbox*houseUnit))
        for home in DockCommerce.homes(width:width) { result.append((home.x,14*houseUnit)) }
        for fir in festiveTrees(width:width) { result.append((fir.x,tree*fir.scale)) }
        for figure in festiveSnowmen(width:width) { result.append((figure.x,snowman*figure.scale)) }
        return result
    }

    static func sceneryPeaks(width: CGFloat) -> [SnowPeak] {
        guard width>200 else { return [] }
        let span=width-2*trafficInset
        let centers=buildingCenters(left:trafficInset,span:span)
        let scale=min(1,max(0.36,span/1250))
        let houseScale=min(0.90,max(0.32,span*0.09/67))
        let occupied = Self.sceneryFootprints(width:width,centers:centers,houseScale:houseScale,
                                             building:31,mailbox:13,tree:15,snowman:14)
        var clear=[CGFloat(43)...(width-43)]
        for (center,radius) in occupied {
            let left=center-radius-3, right=center+radius+3
            clear=clear.flatMap { gap -> [ClosedRange<CGFloat>] in
                if left>=gap.upperBound || right<=gap.lowerBound { return [gap] }
                var rest:[ClosedRange<CGFloat>]=[]
                if left>gap.lowerBound+12 { rest.append(gap.lowerBound...left) }
                if right<gap.upperBound-12 { rest.append(right...gap.upperBound) }
                return rest
            }
        }
        let large=clear.filter { $0.upperBound-$0.lowerBound>24*scale }
            .sorted { ($0.upperBound-$0.lowerBound)>($1.upperBound-$1.lowerBound) }
        return large.prefix(width>=760 ? 8 : 4).enumerated().map { i,gap in
            let size:[CGFloat]=[61,45,33,54,27,41,34,25]
            let height:[CGFloat]=[14.2,10.4,7.2,12.0,5.9,9.2,7.7,5.1]
            let free=gap.upperBound-gap.lowerBound
            let d=min(size[i]*scale,free-3)
            let slip=(free-d)*(i%2==0 ? 0.66 : 0.35)
            return SnowPeak(x:gap.lowerBound+d/2+slip,width:d,height:height[i]*scale,
                            ridge:i%2==0 ? -0.18 : 0.15)
        }
    }

    private func snowPeak(_ peak: SnowPeak) {
        let w=peak.width,h=peak.height,c=w*peak.ridge
        func plump(_ lift: CGFloat) -> NSBezierPath {
            let p=NSBezierPath()
            p.move(to:CGPoint(x:-w/2,y:0))
            p.curve(to:CGPoint(x:c,y:h+lift),controlPoint1:CGPoint(x:-w*0.34,y:h*0.08),controlPoint2:CGPoint(x:c-w*0.23,y:h+lift))
            p.curve(to:CGPoint(x:w*0.27,y:h*0.45),controlPoint1:CGPoint(x:c+w*0.12,y:h+lift),controlPoint2:CGPoint(x:w*0.12,y:h*0.40))
            p.curve(to:CGPoint(x:w/2,y:0),controlPoint1:CGPoint(x:w*0.36,y:h*0.55),controlPoint2:CGPoint(x:w*0.42,y:h*0.10))
            p.close();return p
        }
        frost.withAlphaComponent(0.77).setFill();plump(0).fill()
        let cap=plump(0.3)
        driftPaint?.draw(in:cap,angle:91)
        let rim=NSBezierPath()
        rim.move(to:CGPoint(x:-w*0.33,y:h*0.27))
        rim.curve(to:CGPoint(x:c+w*0.12,y:h*0.78),controlPoint1:CGPoint(x:c-w*0.14,y:h*1.13),controlPoint2:CGPoint(x:c+w*0.04,y:h))
        rim.lineWidth=1.0;rim.lineCapStyle = .round;snow.withAlphaComponent(0.93).setStroke();rim.stroke()
    }

    enum ReefKind: CaseIterable, Hashable {
        case staghorn, seaFan, organPipe, brain, roundedRock, fracturedRock, scallop, conch

        var radius: CGFloat {
            switch self {
            case .staghorn,.seaFan: return 13
            case .organPipe,.brain,.roundedRock,.fracturedRock: return 12
            case .scallop,.conch: return 9
            }
        }
        var tall: Bool { self == .staghorn || self == .seaFan || self == .organPipe }
    }
    struct ReefPatch {
        let kind: ReefKind
        let x: CGFloat
        let scale: CGFloat
        let mirror: Bool
        var radius: CGFloat { kind.radius*scale }
    }

    static func scatteringReef(width: CGFloat, peaks: [SnowPeak]) -> [ReefPatch] {
        guard width>230 else { return [] }
        let span=width-2*trafficInset
        let unit=min(1,max(0.48,span/1040))
        let buildingScale=min(0.90,max(0.32,span*0.09/67))
        let centers=buildingCenters(left:trafficInset,span:span)
        let fixedScenery = Self.sceneryFootprints(width:width,centers:centers,houseScale:buildingScale,
                                                 building:32,mailbox:15,tree:16,snowman:15)
        var blocked = fixedScenery
        for peak in peaks { blocked.append((peak.x,peak.width*0.44)) }
        let design:[(ReefKind,CGFloat,CGFloat)] = [
            (.staghorn,0.075,0.79),(.scallop,0.116,0.66),(.roundedRock,0.184,0.79),
            (.seaFan,0.285,0.86),(.conch,0.326,0.73),(.brain,0.415,0.82),
            (.fracturedRock,0.554,0.86),(.organPipe,0.899,0.77),(.scallop,0.650,0.71),
            (.staghorn,0.733,0.71),(.roundedRock,0.771,0.69),(.conch,0.847,0.86),
            (.seaFan,0.900,0.74),(.brain,0.936,0.69)
        ]
        var patches:[ReefPatch]=[]
        let left: CGFloat=29, right=width-29
        for (i,request) in design.prefix(width>=730 ? 14 : 8).enumerated() {
            let (kind,whereAt,size)=request
            let scale=unit*size,radius=scale*kind.radius
            let target=width*whereAt, limit=Int(min(width*0.083,114))
            var chosen:CGFloat?
            for step in 0...max(0,limit) {
                let delta=CGFloat(step)
                let options=step==0 ? [target] : (i%2==0 ? [target-delta,target+delta] : [target+delta,target-delta])
                for x in options {
                    if x-radius<=left || x+radius>=right { continue }
                    let central = x>=width*0.45 && x<width*0.55
                    if kind.tall && central { continue }
                    var occluded = false
                    for (center, footprint) in blocked {
                        if abs(x-center)<=radius+footprint+2 { occluded=true; break }
                    }
                    if occluded { continue }
                    for patch in patches {
                        if abs(x-patch.x)<=radius+patch.radius+2.8 { occluded=true; break }
                    }
                    if !occluded { chosen=x; break }
                }
                if chosen != nil { break }
            }
            if let x=chosen { patches.append(ReefPatch(kind:kind,x:x,scale:scale,mirror:i%3==1)) }
        }
        // Rehome displaced silhouettes, allowing them to grow from a snowbank
        // where necessary, while avoiding the steps and all fixed scenery.
        if width>=730 {
            func fit(_ kind: ReefKind, size: CGFloat, whereAllowed: (CGFloat)->Bool) -> CGFloat? {
                let radius=kind.radius*size
                let quietCenter = (width * 0.45)..<(width * 0.55)
                var best: CGFloat?
                var bestGap = -CGFloat.infinity
                for point in stride(from:35,through:Int(width)-35,by:2) {
                    let x = CGFloat(point)
                    if !whereAllowed(x) || x-radius<=left || x+radius>=right { continue }
                    if kind.tall && quietCenter.contains(x) { continue }
                    var obstructed = false
                    for (position, footprint) in fixedScenery {
                        if abs(x-position)<=radius+footprint+2 {
                            obstructed = true
                            break
                        }
                    }
                    if obstructed { continue }
                    for patch in patches {
                        if abs(x-patch.x)<=radius+patch.radius+2.8 {
                            obstructed = true
                            break
                        }
                    }
                    if obstructed { continue }
                    var gap = CGFloat.infinity
                    for (position, footprint) in blocked { gap=min(gap,abs(position-x)-footprint) }
                    for patch in patches { gap=min(gap,abs(patch.x-x)-patch.radius) }
                    if gap>bestGap { best=x; bestGap=gap }
                }
                return best
            }
            for (i,kind) in ReefKind.allCases.enumerated() where !patches.contains(where:{ $0.kind==kind }) {
                let size=unit*0.67
                if let candidate=fit(kind,size:size,whereAllowed:{ _ in true }) {
                    patches.append(.init(kind:kind,x:candidate,scale:size,mirror:i%2==0))
                }
            }
            for leftSide in [true,false] {
                let allowed: (CGFloat)->Bool = { leftSide ? $0<width/3 : $0>width*2/3 }
                guard !patches.contains(where:{ allowed($0.x) }) else { continue }
                let size=unit*0.54
                if let candidate=fit(.scallop,size:size,whereAllowed:allowed) {
                    patches.append(.init(kind:.scallop,x:candidate,scale:size,mirror:leftSide))
                }
            }
        }
        return patches
    }

    private func reefDetail(_ kind: ReefKind) {
        func c(_ hex: UInt32)->NSColor {
            NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,
                    blue:CGFloat(hex&255)/255,alpha:1)
        }
        func stroke(_ coords:[(CGFloat,CGFloat)],_ color:NSColor,_ width:CGFloat) {
            line(coords.map{ CGPoint(x:$0.0,y:$0.1) },color,width)
        }
        func face(_ coords:[(CGFloat,CGFloat)],_ color:NSColor) {
            poly(coords.map{ CGPoint(x:$0.0,y:$0.1) },color)
        }
        func snowLip(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat) {
            oval(x,y-1,w,2.5,frost.withAlphaComponent(0.88))
            oval(x+0.5,y-0.12,w-0.7,1.55,snow)
        }
        oval(-13,-1,26,4.6,frost.withAlphaComponent(0.57))
        switch kind {
        case .staghorn:
            let branches:[[(CGFloat,CGFloat)]]=[
                [(0,1),(-2,10),(0,17),(-1,24),(-3,27)],
                [(-2,9),(-7,12),(-9,18),(-8,23)], [(-8,17),(-12,19)],
                [(0,13),(5,16),(7,24),(11,29)], [(6,21),(11,23),(13,26)],
                [(2,8),(7,10),(11,15),(12,20)]
            ]
            for b in branches { stroke(b,c(0x88445c),3.0) }
            for b in branches { stroke(b,c(0xd97588),1.86) }
            for (x,y) in [(-3.0,27.0),(-8,23),(11,29),(13,26),(12,20)] { oval(x-0.95,y-0.7,1.9,1.55,c(0xf6ad9c)) }
            snowLip(-8,2,13)
        case .seaFan:
            let fan=NSBezierPath()
            fan.move(to:CGPoint(x:0,y:2))
            fan.curve(to:CGPoint(x:-12,y:20),controlPoint1:CGPoint(x:-5,y:5),controlPoint2:CGPoint(x:-13,y:14))
            fan.curve(to:CGPoint(x:12,y:21),controlPoint1:CGPoint(x:-5,y:27),controlPoint2:CGPoint(x:5,y:28))
            fan.curve(to:CGPoint(x:0,y:2),controlPoint1:CGPoint(x:14,y:16),controlPoint2:CGPoint(x:6,y:7))
            fan.close();c(0x427d94).setFill();fan.fill()
            for i in -3...3 {
                let h=CGFloat(i)
                let ray=NSBezierPath()
                ray.move(to:CGPoint(x:0,y:3))
                ray.curve(to:CGPoint(x:h*3.9,y:25-abs(h)*1.45),
                          controlPoint1:CGPoint(x:h*1.35,y:12),controlPoint2:CGPoint(x:h*2.65,y:20-abs(h)*0.50))
                ray.lineWidth=0.65;c(0x9ed0ce).setStroke();ray.stroke()
            }
            stroke([(-8,13),(-4,16),(1,16),(6,17),(10,16)],c(0x71b3b7),0.64)
            stroke([(-10,19),(-5,21),(0,21),(6,22),(11,20)],c(0xa1cbcf),0.65)
            snowLip(-6,2,10)
        case .organPipe:
            for (x,w,h) in [(-11.0,6.0,15.0),(-5,7,23),(2,6,18),(7,5,13)] {
                box(x,2,w,h,1.8,c(0x9b6249));box(x+0.8,2,w-1.6,h-0.9,1.360,c(0xe0a270))
                stroke([(x+w*0.33,5),(x+w*0.39,h)],c(0xf3bf8a),0.65)
                oval(x-0.25,h,w+0.5,4.0,c(0xf3bd8f))
                oval(x+0.75,h+1.0,w-1.5,2.15,c(0x714651))
            }
            snowLip(-11,2,21)
        case .brain:
            oval(-11.6,1,23.2,15.5,c(0x705686))
            oval(-10.5,2,21,13.8,c(0x9d80b4))
            for lane in 0..<3 {
                let y=6.0+CGFloat(lane)*3.2
                let p=NSBezierPath();p.move(to:CGPoint(x:-8+CGFloat(lane)*0.8,y:y))
                p.curve(to:CGPoint(x:0,y:y),controlPoint1:CGPoint(x:-6,y:y+4.5),controlPoint2:CGPoint(x:-3,y:y-3.8))
                p.curve(to:CGPoint(x:8-CGFloat(lane)*0.8,y:y+0.3),controlPoint1:CGPoint(x:2.5,y:y+3.9),controlPoint2:CGPoint(x:6,y:y-2.3))
                p.lineWidth=0.81;p.lineCapStyle = .round;c(0xe0b8cf).setStroke();p.stroke()
            }
            snowLip(-6,2,12)
        case .roundedRock:
            oval(-12,0.5,24,11,c(0x4c637c))
            oval(-10.6,2.1,21,10.4,c(0x7891a4))
            oval(-7.6,7.1,8.4,3.5,c(0xa4bbbf))
            stroke([(-9,4),(-6,5.4),(-2,5.1),(1,6.4),(7,5.3)],c(0x586f86),0.76)
            snowLip(-8,10.8,12)
        case .fracturedRock:
            face([(-12,1),(-10,7),(-5,12),(-1,7),(4,17),(11,12),(13,2)],c(0x574e70))
            face([(-10,2),(-8,7),(-4.7,11),(0,6),(4.2,15.8),(8,12),(10,3)],c(0x897c9b))
            face([(4.1,15.5),(8,12),(10,3),(6,4),(2.5,6)],c(0xa3a4bd))
            stroke([(-2,5),(1,7),(2.8,11)],c(0x665e83),0.8)
            snowLip(1.5,14,6.4)
        case .scallop:
            let shell=NSBezierPath()
            shell.move(to:CGPoint(x:0,y:1.5))
            shell.curve(to:CGPoint(x:-8,y:10),controlPoint1:CGPoint(x:-3,y:3),controlPoint2:CGPoint(x:-10,y:7))
            shell.curve(to:CGPoint(x:8,y:10.5),controlPoint1:CGPoint(x:-4,y:17),controlPoint2:CGPoint(x:5,y:17))
            shell.curve(to:CGPoint(x:0,y:1.5),controlPoint1:CGPoint(x:9.5,y:7),controlPoint2:CGPoint(x:4,y:3))
            shell.close();c(0xedbba3).setFill();shell.fill()
            shell.lineWidth=0.74;c(0xa76872).setStroke();shell.stroke()
            for q in -2...2 {
                let f=CGFloat(q)
                stroke([(0,2.7),(f*2.2,10),(f*2.95,14-abs(f))],c(0xb87c78),0.65)
            }
            oval(-1.45,1.4,2.9,2.9,c(0xffe3bf))
        case .conch:
            face([(-7,1),(-9,5),(-5,9),(-1,12),(7,15),(4,11),(9,10),(5,7),(9,5),(3,1)],c(0xab6c85))
            face([(-6.8,2),(-8.3,5),(-4.6,8.6),(-0.8,11.5),(6.2,14),(3.5,10.5),(7.5,9.7),
                  (4.2,7.0),(7.0,5.5),(2.7,2)],c(0xf0bda8))
            stroke([(-5,3),(-7,5.2),(-3,8.8),(1.6,9),(3.8,6.6),(1.1,4.8),(-1.8,5.7),
                    (-0.9,7.2),(0.9,7.0)],c(0xaf6b82),0.82)
            stroke([(0.6,10.7),(3.9,11.4),(5.4,13.2)],c(0xffe6b6),0.74)
        }
    }

    private func drawMapleLeaf(_ leaf: DockWeather.Leaf, flat: Bool=false) {
        let palette=[NSColor(srgbRed:0.79,green:0.22,blue:0.14,alpha:1),
                     NSColor(srgbRed:0.94,green:0.50,blue:0.14,alpha:1),
                     NSColor(srgbRed:0.72,green:0.27,blue:0.21,alpha:1)]
        let jagged:[(CGFloat,CGFloat)]=[(-0.8,-4),(-3.7,-4.3),(-3.2,-2),(-7.0,-1.0),(-5.1,0.4),
            (-6.7,3.6),(-3.8,2.8),(-3.1,4.7),(-1.7,2.4),(0,7.5),(1.7,2.4),(3.1,4.7),(3.8,2.8),
            (6.7,3.6),(5.1,0.4),(7,-1),(3.2,-2),(3.7,-4.3),(0.8,-4)]
        pose(leaf.position.x,leaf.position.y,leaf.scale,leaf.scale*(flat ? 0.61 : 1),angle:leaf.angle) {
            poly(jagged.map { CGPoint(x:$0.0,y:$0.1) },palette[leaf.tint].withAlphaComponent(leaf.opacity))
            line([CGPoint(x:-0.7,y:-6.8),CGPoint(x:0,y:-3.8),CGPoint(x:0,y:3.8)],
                 gold.withAlphaComponent(leaf.opacity*0.70),0.59)
        }
    }

    private func windRibbons(width: CGFloat,time: CGFloat) {
        for i in 0..<30 {
            let j=CGFloat(i)
            let u=(j*0.179+time*0.25).truncatingRemainder(dividingBy:1)
            let direction=DockWeather.direction(at:time)
            let xUnit=direction>0 ? u : 1-u
            let strength=DockWeather.gust(at:time,x:xUnit)
            guard abs(strength)>0.23 else { continue }
            let x=xUnit*width
            let y=ground+7+(j*13).truncatingRemainder(dividingBy:40)+sin(time*2.6+j)*2.3
            let length=(24+(j*10).truncatingRemainder(dividingBy:64))*abs(strength)
            let path=NSBezierPath()
            path.move(to:CGPoint(x:x-direction*length,y:y-0.6))
            path.curve(to:CGPoint(x:x,y:y+1.2),controlPoint1:CGPoint(x:x-direction*length*0.70,y:y+1.0),
                       controlPoint2:CGPoint(x:x-direction*length*0.28,y:y+2.2))
            path.lineWidth=0.52+0.55*abs(strength);path.lineCapStyle = .round
            snow.withAlphaComponent(abs(strength)*(i%3==0 ? 0.39 : 0.30)).setStroke();path.stroke()
        }
    }

    struct FestiveSnowman {
        let x: CGFloat
        let scale: CGFloat
        let cluster: Int
        let setback: CGFloat
    }

    static func festiveSnowmen(width: CGFloat) -> [FestiveSnowman] {
        guard width>200 else { return [] }
        let span=width-2*trafficInset
        let centers=buildingCenters(left:trafficInset,span:span)
        let unit=min(0.90,max(0.32,span*0.09/67))
        let trees=festiveTrees(width:width)
        let placements:[(Int,CGFloat,CGFloat,Int,CGFloat)] = [
            (0,42,0.57,0,0.4),(1,-48,0.64,1,1.1),
            (2,-72,0.73,2,0.4),(2,-53,0.48,2,2.6),
            (4,-57,0.61,3,1.0),(4,-39,0.40,3,2.5),
            (5,42,0.65,4,0.9),(6,87,0.54,5,1.9)
        ]
        var snowmen:[FestiveSnowman]=[]
        for (building,offset,size,cluster,setback) in placements {
            let x=centers[building]+offset*unit
            let scale=size*unit
            let radius=14*scale
            guard x-radius>54,x+radius<width-54,
                  !(width*0.45..<width*0.55).contains(x),
                  centers.allSatisfy({ abs(x-$0)>radius+24*unit }),
                  trees.allSatisfy({ abs(x-$0.x)>radius+11*$0.scale }),
                  snowmen.allSatisfy({ abs(x-$0.x)>radius+13*$0.scale }) else { continue }
            snowmen.append(FestiveSnowman(x:x,scale:scale,cluster:cluster,setback:setback))
        }
        return snowmen
    }

    enum EaveKind { case lantern, knot }
    struct EaveDecoration {
        let kind: EaveKind
        let x: CGFloat
        let y: CGFloat
        var size: CGFloat=1
    }

    static func festiveEaves(_ building: Building) -> [EaveDecoration] {
        switch building {
        case .rock: return [.init(kind:.lantern,x:-19,y:23,size:0.89)]
        case .moai: return [.init(kind:.knot,x:-19,y:44),.init(kind:.lantern,x:19,y:44,size:0.92)]
        case .pineapple: return [.init(kind:.lantern,x:-21,y:34),.init(kind:.knot,x:21,y:40,size:0.83)]
        case .krab: return [.init(kind:.lantern,x:-24,y:34),.init(kind:.lantern,x:24,y:34)]
        case .bucket: return [.init(kind:.knot,x:-16,y:37),.init(kind:.lantern,x:17,y:37,size:0.92)]
        case .dome: return [.init(kind:.lantern,x:21,y:32,size:0.88)]
        case .boatingSchool: return [.init(kind:.lantern,x:-25,y:31),.init(kind:.knot,x:25,y:31)]
        }
    }

    private func festiveLantern() {
        let carmine=NSColor(srgbRed:0.64,green:0.07,blue:0.13,alpha:1)
        let scarlet=NSColor(srgbRed:1,green:0.31,blue:0.25,alpha:1)
        let amber=NSColor(srgbRed:1,green:0.55,blue:0.29,alpha:1)
        line([CGPoint(x:0,y:0),CGPoint(x:0,y:-3.2)],gold,0.82)
        oval(-7.3,-15,14.6,16,amber.withAlphaComponent(0.15))
        oval(-4.5,-10.6,9,7.4,carmine)
        oval(-3.9,-10.1,7.8,6.8,red)
        oval(-2.5,-9.8,5.0,6.3,scarlet)
        oval(-0.9,-9.3,1.8,5.4,amber)
        box(-2.8,-4,5.6,0.85,0.35,gold)
        box(-2.6,-10.75,5.2,0.85,0.35,gold)
        line([CGPoint(x:0,y:-10.8),CGPoint(x:0,y:-13.4)],gold,0.73)
        poly([CGPoint(x:0,y:-12.4),CGPoint(x:1.5,y:-15),CGPoint(x:-1.5,y:-15)],red)
    }

    private func festiveKnot() {
        let cord=NSColor(srgbRed:1,green:0.28,blue:0.29,alpha:1)
        let gem=NSColor(srgbRed:0.59,green:0.08,blue:0.13,alpha:1)
        line([CGPoint(x:0,y:0),CGPoint(x:0,y:-3)],cord,0.95)
        for (cx,cy) in [(-2.55,-5.2),(2.55,-5.2),(-2.45,-8.1),(2.45,-8.1)] {
            let loop=NSBezierPath(ovalIn:CGRect(x:cx-1.45,y:cy-1.1,width:2.9,height:2.2))
            loop.lineWidth=0.86
            cord.setStroke()
            loop.stroke()
        }
        let diamond=[CGPoint(x:0,y:-2.9),CGPoint(x:3.1,y:-6.7),CGPoint(x:0,y:-10.25),CGPoint(x:-3.1,y:-6.7)]
        poly(diamond,gem)
        line(diamond+[diamond[0]],cord,0.95)
        line([CGPoint(x:-1.65,y:-6.7),CGPoint(x:0,y:-5.45),CGPoint(x:1.65,y:-6.7),CGPoint(x:0,y:-7.97),CGPoint(x:-1.65,y:-6.7)],gold,0.62)
        for side in [-1.0,1.0] {
            line([CGPoint(x:0,y:-9.6),CGPoint(x:side*1.4,y:-12.0),CGPoint(x:side*2.1,y:-14.4)],cord,0.84)
            oval(side*2.1-0.6,-15.05,1.2,1.45,gold)
        }
    }

    struct HandleLight {
        let x: CGFloat
        let y: CGFloat
        let tint: Int
    }
    static let bucketHandleLights: [HandleLight] = [
        .init(x:-22,y:41,tint:0),.init(x:-22.6,y:46.5,tint:1),
        .init(x:-19.5,y:51.8,tint:0),.init(x:-14,y:54.1,tint:3),
        .init(x:-7,y:54.2,tint:0),.init(x:0,y:54,tint:2),
        .init(x:7,y:54.2,tint:0),.init(x:13.8,y:54.1,tint:1),
        .init(x:19.3,y:51.8,tint:0),.init(x:22.1,y:46.6,tint:3),
        .init(x:22,y:41,tint:0)
    ]

    static let bucketBulbDiameter: CGFloat=4.25
    static func bucketLightPulse(index: Int, at seconds: CGFloat) -> CGFloat {
        let phase=seconds*2.72-CGFloat(index)*0.76+0.65
        let wave=max(0,min(1,(sin(phase)+0.47)/1.25))
        return wave*wave*(3-2*wave)
    }

    private static let bucketLightColors=[
        NSColor(srgbRed:1,green:0.14,blue:0.21,alpha:1),
        NSColor(srgbRed:1,green:0.76,blue:0.19,alpha:1),
        NSColor(srgbRed:0.30,green:1,blue:0.57,alpha:1),
        NSColor(srgbRed:0.30,green:0.76,blue:1,alpha:1)
    ]
    private static let bucketLightHalos=bucketLightColors.map { tint in
        CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:[
            tint.withAlphaComponent(0.79).cgColor,tint.withAlphaComponent(0.42).cgColor,
            tint.withAlphaComponent(0.14).cgColor,tint.withAlphaComponent(0).cgColor
        ] as CFArray,locations:[0,0.30,0.65,1])
    }

    private func bucketHandleLights() {
        let bulbs=Self.bucketHandleLights
        let cable=NSColor(srgbRed:0.23,green:0.20,blue:0.24,alpha:1)
        let strengths=bulbs.indices.map { Self.bucketLightPulse(index:$0,at:model.clock) }
        line(bulbs.map { CGPoint(x:$0.x,y:$0.y+1.55) },cable,0.76)
        // Glows go behind the entire string, so even adjacent lamps remain distinct.
        if let g=NSGraphicsContext.current?.cgContext {
            g.saveGState()
            for (index,b) in bulbs.enumerated() {
                let pulse=strengths[index]
                guard pulse>0.05, let glow=Self.bucketLightHalos[b.tint] else { continue }
                let point=CGPoint(x:b.x,y:b.y)
                g.setAlpha(pulse)
                g.drawRadialGradient(glow,startCenter:point,startRadius:0,
                                     endCenter:point,endRadius:4.6+2.1*pulse,options:[])
            }
            g.restoreGState()
        }
        for (index,b) in bulbs.enumerated() {
            let pulse=strengths[index],color=Self.bucketLightColors[b.tint]
            let radius=Self.bucketBulbDiameter/2
            let dark=color.blended(withFraction:0.72,of:cable) ?? cable
            let glass=dark.blended(withFraction:pulse,of:color) ?? color
            box(b.x-0.85,b.y+1.15,1.70,1.72,0.34,cable)
            oval(b.x-radius-0.22,b.y-radius-0.22,(radius+0.22)*2,(radius+0.22)*2,cable)
            oval(b.x-radius,b.y-radius,radius*2,radius*2,glass)
            if pulse>0.05 {
                let coreSize=1.0+1.25*pulse
                oval(b.x-coreSize*0.60,b.y-coreSize*0.35,coreSize,coreSize,
                     snow.withAlphaComponent(0.96*pulse))
                oval(b.x+0.64,b.y-0.95,0.75,0.60,color.withAlphaComponent(0.46*pulse))
            }
        }
    }

    private func festiveFir(_ seed: Int) {
        let evergreen=NSColor(srgbRed:0.09,green:0.31,blue:0.26,alpha:1)
        let branch=NSColor(srgbRed:0.17,green:0.47,blue:0.34,alpha:1)
        let bark=NSColor(srgbRed:0.37,green:0.22,blue:0.20,alpha:1)
        oval(-14.5,-1,29,4.1,frost.withAlphaComponent(0.64))
        box(-2,0,4,8,1,bark)
        func twig(_ y: CGFloat,_ half: CGFloat,_ tail: CGFloat) {
            let peak=CGPoint(x:0,y:y+14)
            let edges=[CGPoint(x:-half,y:y+1),CGPoint(x:-half*0.51,y:y-1.7),CGPoint(x:-half*0.29,y:y+0.7),
                       CGPoint(x:half*0.16,y:y-1.7),CGPoint(x:half*0.51,y:y+0.8),CGPoint(x:half,y:y+tail)]
            poly([peak]+edges,evergreen)
            poly([peak,CGPoint(x:-half,y:y+1),CGPoint(x:-half*0.49,y:y-0.7),CGPoint(x:0,y:y+1.5)],branch)
            line([CGPoint(x:-half*0.86,y:y+2),CGPoint(x:-half*0.57,y:y+1.5),
                  CGPoint(x:-half*0.18,y:y+3.0),CGPoint(x:half*0.16,y:y+0.75),CGPoint(x:half*0.73,y:y+2.1)],frost,2.8)
            line([CGPoint(x:-half*0.83,y:y+2.7),CGPoint(x:-half*0.55,y:y+2.25),
                  CGPoint(x:-half*0.18,y:y+3.55),CGPoint(x:half*0.16,y:y+1.5),CGPoint(x:half*0.69,y:y+2.65)],snow,1.5)
        }
        twig(5,15,0.9);twig(13,12,0.8);twig(21,8.5,0.7);twig(27,5.8,0.5)
        let bulbs=[(-8.0,9.0),(4.6,10),(-5.9,17),(7.5,16),(1.3,20),(-2.5,25),(3,28)]
        for (i,bulb) in bulbs.enumerated() {
            let tint=(i+seed)%3==0 ? red : gold
            let phase=sin(model.clock*1.8+CGFloat(i+seed)*1.4)
            oval(bulb.0-1.7,bulb.1-1.7,3.4,3.4,tint.withAlphaComponent(0.12+0.07*phase))
            oval(bulb.0-0.85,bulb.1-0.85,1.7,1.7,tint)
        }
        if seed%2==0 {
            let star=(0..<10).map { i -> CGPoint in
                let angle=CGFloat.pi/2+CGFloat(i)*CGFloat.pi/5
                let r: CGFloat=i%2==0 ? 3.6 : 1.55
                return CGPoint(x:cos(angle)*r,y:42+sin(angle)*r)
            }
            poly(star,gold)
        } else { oval(-1.25,39,2.5,2.5,snow) }
    }

    private func newYearScarf(_ resident: DockResident, stride: ResidentStride) {
        let collar: (x: CGFloat,y: CGFloat,w: CGFloat,tail: CGFloat)
        switch resident {
        case .sponge: collar=(0,14.2,14.1,5.2)
        case .star: collar=(0,12.65,9.8,5.0)
        case .squid: collar=(0,13.6,9.1,5.8)
        case .crab,.larry: collar=(0,14.4,12.9,5.2)
        case .plankton: collar=(0,12.8,6.5,5.1)
        case .sandy,.frenchNarrator: collar=(0,12.6,13.8,5.6)
        case .gary: collar=(7.6,6.6,6.0,3.8)
        case .karen: collar=(0,13.0,6.1,5.6)
        case .flyingDutchman: collar=(0,14.6,11.7,6.1)
        default: collar=(0,13.7,11.5,5.7)
        }
        let brocade=NSColor(srgbRed:0.95,green:0.12,blue:0.21,alpha:1)
        let shade=NSColor(srgbRed:0.58,green:0.03,blue:0.09,alpha:1)
        let shine=NSColor(srgbRed:1.0,green:0.38,blue:0.34,alpha:1)
        let f=stride.clothFlutter
        pose(collar.x,collar.y) {
            let k = -collar.w*0.30
            let tip = k - collar.tail*0.69 - f*1.12
            let drop = -collar.tail + f*0.68
            let tail=[CGPoint(x:k+1.5,y:0),CGPoint(x:k+0.4,y:-2.1),
                      CGPoint(x:tip+1.65,y:drop-0.6),CGPoint(x:tip-0.9,y:drop),
                      CGPoint(x:k-1.4,y:-1.7)]
            poly(tail,shade)
            let fold=[CGPoint(x:k+0.8,y:-0.25),CGPoint(x:k-0.5,y:-2),
                      CGPoint(x:tip+0.95,y:drop-0.42),CGPoint(x:tip-0.65,y:drop)]
            poly(fold,brocade)
            line([CGPoint(x:tip-0.27,y:drop+0.37),CGPoint(x:tip+1.08,y:drop+0.05)],gold,0.66)
            box(-collar.w/2,-1.05,collar.w,2.7,0.95,shade)
            box(-collar.w/2+0.4,-0.59,collar.w-0.8,1.82,0.70,brocade)
            line([CGPoint(x:-collar.w*0.37,y:0.67),CGPoint(x:collar.w*0.37,y:0.67)],shine,0.46)
            oval(k-1.0,-1.32,2.4,2.35,brocade)
        }
    }

    private struct GiftClaws {
        let carrying:Bool
        let reach:CGFloat
        let raise:CGFloat
        let pickX:CGFloat
    }

    private func residentSprite(_ r: DockResident, gait: CGFloat, wearScarf: Bool=true, giftClaws:GiftClaws?=nil) {
        func paint(_ h: UInt32) -> NSColor {
            NSColor(srgbRed:CGFloat((h>>16)&255)/255,green:CGFloat((h>>8)&255)/255,blue:CGFloat(h&255)/255,alpha:1)
        }
        func path(_ a:[(CGFloat,CGFloat)],_ c:NSColor,_ w:CGFloat) {
            line(a.map{CGPoint(x:$0.0,y:$0.1)},c,w)
        }
        func shape(_ a:[(CGFloat,CGFloat)],_ c:NSColor) {
            poly(a.map{CGPoint(x:$0.0,y:$0.1)},c)
        }
        func face(_ y:CGFloat,_ spacing:CGFloat=3) {
            for x in [-spacing,spacing] {
                oval(x-2.45,y-0.3,4.9,5.8,ink)
                oval(x-2,y,4,5.2,snow)
                oval(x-0.10,y+1.4,1.75,2.55,ink)
            }
            path([(-2,y-2),(0,y-3),(2.3,y-2.05)],ink,0.65)
        }
        let stride=ResidentStride(gait)
        let phase=stride.sine
        if r.isGuestSprite {
            guestSprite(r,stride:stride)
            if wearScarf { pose(stride.torsoShift,stride.torsoLift) { newYearScarf(r,stride:stride) } }
            return
        }
        let base: NSColor
        switch r {
        case .sponge: base=paint(0xffdb54)
        case .star: base=paint(0xec8295)
        case .squid: base=paint(0x82c8bf)
        case .crab: base=paint(0xf14e59)
        case .plankton: base=paint(0x75b453)
        case .sandy: base=paint(0xc68659)
        case .gary: base=paint(0x85d4da)
        case .pearl: base=paint(0x9ca7c4)
        case .karen: base=paint(0x799fac)
        case .larry: base=paint(0xff735e)
        case .puff: base=paint(0xf3c682)
        case .bubbleBass: base=paint(0x78b79d)
        case .mermaidMan: base=paint(0xffa558)
        case .barnacleBoy: base=paint(0xb44851)
        case .flyingDutchman: base=paint(0x86e4b4)
        case .frenchNarrator: base=paint(0xcbb75c)
        case .fish: base=paint(0x9c83d7)
        default: return
        }
        oval(-10,-2,20,4,ink.withAlphaComponent(0.29))
        if r == .gary {
            pose(0,0.17+max(0,phase)*0.22) {
                oval(-11,0,22,7,base)
                oval(-8,3,13,13,ink);oval(-7.2,3.6,11.5,11.3,paint(0xe699b2))
                path([(-4,11),(1,12),(3,9),(1,6),(-2,7),(-2,9),(0,9)],paint(0xa44464),1.1)
                for x in [5.0,9.0] { path([(x,4),(x+1,12)],base,1.3);oval(x-0.3,11,3.5,4,gold);oval(x+1,12,1.5,1.8,red) }
                if wearScarf { newYearScarf(r,stride:stride) }
            }
            return
        }
        if r == .flyingDutchman {
            pose(stride.torsoShift,1.5+phase*0.75) {
                shape([(-8,9),(-5,4),(phase-9,0),(-1,2),(7,8),(9,19),(-7,21)],base)
                oval(-7,14,14,12,paint(0x52a982));face(18)
                shape([(-9,24),(-7,30),(-1,27),(9,30),(10,24)],paint(0x344941))
                if wearScarf { newYearScarf(r,stride:stride) }
            }
            return
        }
        let pants: NSColor
        switch r {
        case .star: pants=paint(0x97cf63)
        case .sponge: pants=paint(0x9e613a)
        case .crab,.squid,.puff: pants=paint(0x5b84b8)
        case .sandy,.barnacleBoy,.mermaidMan: pants=snow
        default: pants=ink
        }
        // The supporting shoe stays on the ledge; only the swing leg lifts.
        let sides: [CGFloat] = stride.sine>=0 ? [-1,1] : [1,-1]
        for side in sides {
            let hip=side*2.8+stride.torsoShift
            let dx=stride.footX(side),dy=stride.footY(side)
            let x=side*2.9+dx
            let width: CGFloat=r == .plankton ? 1.55 : 2.6
            path([(hip,7+stride.torsoLift),(hip+dx*0.49+dy*0.15,4.35+dy*0.59),(x,1.05+dy)],r == .crab ? paint(0xce3036) : pants,width)
            oval(x-1.3,dy-0.25,r == .plankton ? 3.1 : 4.5,r == .plankton ? 1.55 : 2.05,ink)
        }
        func arms(_ x: CGFloat,_ y: CGFloat,_ reach: CGFloat,_ width: CGFloat,_ tint: NSColor) {
            for side in [-1.0,1.0] {
                let hand=side*reach+stride.handX(side)
                let rise=stride.handY(side)
                path([(side*x,y),(side*(x+1.1)+stride.handX(side)*0.52,y-2.05+rise*0.45),(hand,y-4.3+rise)],tint,width)
                oval(hand-width*0.54,y-4.6+rise,width*1.18,width*0.98,tint)
            }
        }
        pose(stride.torsoShift,stride.torsoLift) {
            switch r {
            case .sponge:
                box(-8.8,6,17.6,22,3,ink);box(-8,7,16,20.5,2.6,base)
                for (x,y) in [(-5.9,23.0),(4.7,24.4),(-5.6,16.0),(5.6,19.2)] { oval(x,y,1.9,1.8,paint(0xbcb347)) }
                box(-7.9,7,15.8,5,0.7,pants);box(-7.9,11,15.8,2.9,0.6,snow)
                shape([(-1.8,13),(2,13),(0,9)],red)
                arms(7.8,14,10.7,1.72,base)
                face(19);box(-1.7,15.2,3.4,1.9,0.3,snow)
            case .star:
                arms(5.1,17,9.7,3.1,base)
                shape([(-8,8),(-7,14),(-5,19),(0,28),(5,20),(7,14),(8,8)],ink)
                shape([(-7,8),(-6,14),(-4,19),(0,27),(4,19),(6,14),(7,8)],base)
                box(-7,6,14,5.5,1.4,pants)
                oval(-4,7,3.3,2.5,paint(0x9955a5));oval(3,9,2.1,2,paint(0x9955a5))
                face(16,2.5)
            case .squid:
                box(-5,7,10,10,2,paint(0xd8a265)); oval(-9,14,18,14,ink);oval(-8.1,14.8,16.2,12.5,base)
                face(18);oval(0.5,13.5,4.3,6.1,base)
                arms(4.9,13,8.5,1.8,base)
            case .crab:
                let red=paint(0xe93636),light=paint(0xff6053),edge=paint(0x672026)
                let blue=paint(0x99d9ee),seam=paint(0x3d709f)
                let violet=paint(0x8170b4),darkViolet=paint(0x4b3f78)
                // The two tall, pale eyes and the broad red head remain visible above both claws.
                for side:CGFloat in [-1,1] {
                    let x=side*4.7
                    path([(side*3.6,20.5),(x,27.2)],edge,3.9)
                    path([(side*3.6,20.5),(x,27.2)],red,2.45)
                    oval(x-2.8,23.7,5.6,9.4,edge)
                    oval(x-2.23,24.26,4.46,8.3,paint(0xe0efb8))
                    oval(x-0.65,26.5,1.54,4.1,ink)
                    oval(x-0.45,29.2,0.7,0.83,snow)
                    path([(x-1.7,32.3),(x-2.15,34.0)],edge,0.68)
                    path([(x+1.24,32.0),(x+1.77,33.63)],edge,0.68)
                }
                oval(-9.8,12.0,19.6,12.5,edge)
                oval(-9.1,12.52,18.2,11.29,red)
                // Pointed, upturned nose, grin and cheek crease.
                shape([(1.3,20.0),(5.0,20.9),(11.9,21.9),(10.0,18.5),(6.5,17.0),(2.5,17.1)],edge)
                shape([(1.9,20.0),(5.1,20.55),(10.97,21.31),(8.84,18.71),(5.8,17.55),(2.5,17.59)],light)
                shape([(-6.2,19.0),(-3.0,17.6),(1.54,17.15),(4.04,18.0),(2.0,14.72),(-2.78,14.82)],edge)
                shape([(-5.78,18.65),(-2.7,17.48),(2.78,17.5),(1.5,16.6),(-3.56,16.66)],snow)
                path([(-6.85,18.15),(-6.1,19.2),(-5.25,19.5)],edge,0.60)
                // Short-sleeved blue shirt, folded collar and purple trousers with a gold buckle.
                box(-7.9,5.5,15.8,6.9,2,darkViolet)
                box(-7.2,5.9,14.4,5.8,1.65,violet)
                shape([(-8.1,14),(-5.6,15.35),(5.6,15.35),(8.1,14),(7.8,9.5),(-7.8,9.5)],seam)
                shape([(-8.0,13.5),(-5.6,14.83),(5.6,14.83),(8,13.5),(7.2,10.15),(-7.2,10.15)],blue)
                shape([(-5.6,15.0),(-0.55,14.23),(-3.07,11.7)],paint(0xd3f2f7))
                shape([(5.6,15.0),(0.55,14.23),(3.07,11.7)],paint(0xd3f2f7))
                box(-7.55,8.15,15.1,2.02,0.38,ink)
                box(-2.15,7.77,4.3,2.79,0.43,paint(0xffcf54))
                box(-1.37,8.37,2.74,1.53,0.23,ink)
                path([(0,9.08),(1.7,9.08)],paint(0xffcf54),0.60)
                for side:CGFloat in [-1,1] {
                    var hand=side*12.6+stride.handX(side),y=12.9+stride.handY(side)
                    var tilt=side*11.0
                    if let claws=giftClaws {
                        if side<0,claws.carrying {hand = -15;y=11.4;tilt = -26}
                        if side>0 {
                            let idle=9.4+stride.handX(side)
                            hand=idle*(1-claws.reach)+claws.pickX*claws.reach+5*claws.raise
                            y=(13.5+stride.handY(side))*(1-claws.reach)+0.2*claws.reach+12*claws.raise
                            tilt=11-53*claws.reach+21*claws.raise
                        }
                    }
                    let elbow=side*10.8+(hand-side*12.0)*0.32
                    path([(side*6.35,13.25),(elbow,11.7),(hand,y+2.15)],edge,3.62)
                    path([(side*6.35,13.25),(elbow,11.7),(hand,y+2.15)],red,2.32)
                    path([(side*6.35,13.25),(side*8.75,12.57)],blue,3.53)
                    pose(hand,y,side,1,angle:tilt) {
                        // Forked silhouettes rather than the old small oval hands.
                        shape([(-3.6,-0.45),(-5.7,1.3),(-6.55,4.65),(-5.14,7.75),
                               (-2.06,9.48),(1.55,9.7),(4.68,8.2),(6.24,5.69),(4.82,4.76),
                               (2.5,5.45),(1.67,4.66),(5.85,3.79),(5.22,1.37),(2.15,-0.52)],edge)
                        shape([(-3.17,0.22),(-5.06,1.79),(-5.86,4.61),(-4.55,7.42),
                               (-1.87,8.9),(1.37,9.06),(4.13,7.79),(5.44,5.88),(4.65,5.37),
                               (2.47,6.05),(0.78,4.5),(5.15,3.33),(4.5,1.69),(1.98,0.14)],red)
                        path([(-4.25,4.12),(-3.68,6.07),(-1.64,7.60),(0.64,7.96)],light,0.9)
                    }
                }
            case .larry:
                oval(-8.5,6,17,15,ink);oval(-8,6.7,16,14.2,base)
                box(-6.5,6.5,13,5,1.3,pants)
                for x in [-3.3,3.3] { path([(x,17),(x,24)],base,2);oval(x-2,21,4,6,snow);oval(x,23,1.8,2.9,ink) }
                for side in [-1.0,1.0] {
                    var hand=side*9.4+stride.handX(side), y=13.5+stride.handY(side)
                    if let giftClaws {
                        if side<0,giftClaws.carrying {hand = -15;y=11.4}
                        if side>0 {
                            hand=hand*(1-giftClaws.reach)+giftClaws.pickX*giftClaws.reach+5*giftClaws.raise
                            y=y*(1-giftClaws.reach)+0.2*giftClaws.reach+12*giftClaws.raise
                        }
                    }
                    path([(side*5,12),(side*7,11.3),(hand,y)],base,2.2)
                    oval(hand-3.8,y,7.6,5.8,base)
                    shape([(hand,y+5.8),(hand+2*side,y+5.8),(hand+side,y+2)],ink)
                }
            case .plankton:
                oval(-4,6,8,18,base);oval(-3,14.2,6,5,gold);oval(0,15,2,3,red)
                path([(-1,23),(-4,29),(-5,31)],base,1);path([(1,23),(5,30),(6,29)],base,1)
                arms(3.1,12.3,5.4,1.2,base)
            case .sandy,.frenchNarrator:
                arms(5.2,12,7.8,2.3,snow)
                oval(-7,6,14,15,snow);oval(-9,12,18,17,ink);oval(-8,13,16,15,paint(0xa7dee7))
                oval(-6.5,13,13,13,base)
                if r == .sandy { oval(-6,24,4,4,base);oval(3,24,4,4,base);oval(4.3,25,5.2,4.7,red) }
                else { box(-7,18,14,5,1.3,paint(0x835c43)) }
                face(17)
                oval(-5,11,2.5,2.3,red)
            case .karen:
                box(-8,15,16,11,1.5,ink);box(-6.8,16.2,13.6,8.5,1,base)
                path([(-6,20),(-3,20),(-2,23),(0,18),(2,21),(6,21)],paint(0xbdf9cd),1.1)
                box(-2,6,4,10,0.7,base)
                arms(2.1,12,6.0,1.65,base)
            default:
                box(-6.5,6,13,12,2,pants)
                oval(-8,13,16,15,ink);oval(-7,14,14,13,base)
                switch r {
                case .pearl: oval(-10,16,9,7,base);shape([(-7,25),(-9,30),(-2,27)],base);box(-5,7,10,6,1,paint(0xe37ca3))
                case .puff: oval(-8,14,16,5,paint(0xf6e1ba));box(-4,25,8,4,1,paint(0x4b679e))
                case .bubbleBass: oval(-8,7,16,10,base);oval(-6,3,12,8,paint(0xe4d19c))
                case .mermaidMan: box(-6,17,12,4,1,paint(0xa487be));oval(-5,24,10,5,snow)
                case .barnacleBoy: box(-6,17,12,4,1,ink);box(-6,25,12,3,1,snow)
                default:
                    shape([(-7,19),(-12,25),(-12,15)],base)
                }
                face(19,2.7)
                arms(5.8,13,8.8,1.8,base)
            }
            if wearScarf { newYearScarf(r,stride:stride) }
        }
    }

    private func guestSprite(_ role: DockResident, stride: ResidentStride) {
        let c=Self.hotDogColor
        func path(_ coords:[(CGFloat,CGFloat)],_ color:NSColor,_ weight:CGFloat) {
            line(coords.map { CGPoint(x:$0.0,y:$0.1) },color,weight)
        }
        func shape(_ coords:[(CGFloat,CGFloat)],_ color:NSColor) {
            poly(coords.map { CGPoint(x:$0.0,y:$0.1) },color)
        }
        func eyes(_ y:CGFloat,_ spacing:CGFloat=2.9) {
            for x in [-spacing,spacing] {
                oval(x-2.4,y,4.9,5.9,ink);oval(x-2,y+0.4,4,5.1,snow);oval(x+0.1,y+1.45,1.6,2.4,ink)
            }
        }
        func head(_ color:NSColor, width:CGFloat=16, height:CGFloat=13, y:CGFloat=14) {
            oval(-width/2,y,width,height,ink);oval(-width/2+0.8,y+0.7,width-1.6,height-1.3,color)
        }
        func coat(_ color:NSColor, width:CGFloat=13) {
            box(-width/2,6,width,12,2,ink);box(-width/2+0.6,6.7,width-1.2,10.7,1.65,color)
            for j in [-1.0,1.0] {
                let hand=stride.handX(j)
                path([(j*width/2,13),(j*(width/2+2.3)+hand*0.55,10),(j*(width/2+3.7)+hand,8+stride.handY(j))],color,1.8)
            }
        }
        oval(-10,-1.6,20,3.3,ink.withAlphaComponent(0.23))
        if role != .dirtyBubble && role != .spot {
            for side in [-1.0,1.0] {
                let x=stride.footX(side)+side*3
                let lift=stride.footY(side)
                path([(side*2.7,8),(x,1+lift)],ink,2.2)
                oval(x-1.7,lift-0.2,4.5,2.1,ink)
            }
        }
        pose(stride.torsoShift,stride.torsoLift) {
            switch role {
            case .squilliam:
                coat(c(0x8d293f))
                head(c(0x87c8b2),width:18,height:15)
                eyes(19)
                path([(-5.4,24.7),(-2.8,26.0),(0,25.1),(4.9,26.2)],ink,2.1)
                oval(-1.4,15.5,5.5,6.9,c(0x79bba6));path([(-5,16),(-2,15),(1,15.7)],ink,0.72)
                path([(-4,14),(0,10),(3,14)],gold,0.85)
            case .doodleBob:
                shape([(-8,6),(-8.7,25),(-5,27),(3,25.9),(8.3,27),(8,7)],ink)
                shape([(-7,7),(-7.4,24),(-4.8,25.7),(2.9,24.4),(7.2,25.5),(6.7,8)],c(0xf4f0db))
                eyes(17.8,2.8)
                path([(-5,15.8),(-2,14.7),(1,15.8),(4,14.55)],ink,0.92)
                path([(7.6,12),(13.0,18.4),(14.4,23.0)],gold,2.4)
                shape([(14,22.2),(15.7,25.5),(15.4,21.2)],ink)
                path([(-5,22),(-4,22.5),(-5,23.7)],c(0x736666),0.68)
            case .manRay:
                coat(c(0x344b8e),width:16)
                head(c(0x7253b5),width:18,height:14)
                shape([(-9,19),(-6,26),(-3,29),(0,25),(4,29),(9,23),(8,18)],c(0x533c9a))
                box(-5.9,19,11.7,3,1,c(0x9bddfa));path([(-1.2,19),(0.9,22)],ink,1.02)
                box(-5.7,9,11.4,1.65,0.38,c(0xf0bf59))
            case .dirtyBubble:
                oval(-11,6,22,23,ink);oval(-10.5,7,21,21.5,c(0x9c6945));oval(-9.6,12.4,18.2,15.5,c(0xbe8d61))
                oval(-7.1,21.7,5,3.9,c(0xf8d4a0));eyes(16.9)
                path([(-5,17),(-3.4,18.7),(0,17.9),(4.4,18.4)],c(0x5a322c),0.93)
                path([(-4,13),(1,11.4),(5,13.7)],ink,1.1)
            case .bubbleBuddy:
                let pale=c(0x9ce8ff), ring=c(0x61b6d6)
                oval(-7.8,6,15.6,14.4,ring);oval(-7,6.7,14,12.5,pale)
                oval(-9,14,18,14.5,ring);oval(-8.1,14.8,16.2,12.8,pale)
                oval(-5.9,23.1,4.2,2.9,snow);eyes(18.0)
                path([(-7.5,11),(-10,8.7)],pale,2.8);path([(7,11.8),(9.2,10)],pale,2.8)
                path([(-3,15.8),(0,14.7),(3,15.8)],ring,0.86)
            case .jenkins:
                coat(c(0x80734b),width:13.9)
                head(c(0xa8a766),width:16.2,y:14)
                box(-9.2,24,18.4,2.2,0.8,c(0x806344))
                box(-5.5,25.5,11,4.0,0.72,c(0x987b57))
                eyes(17.5,2.9)
                path([(-5,16.5),(-3.2,15.4),(-0.2,16.4),(2,15.4),(5,16.4)],snow,1.2)
                path([(9,11),(11,1)],c(0x88614b),1.2)
            case .grandma:
                coat(c(0xa87da5),width:15)
                head(c(0xefc066),width:16,y:14)
                oval(-7,24,14.1,4.5,c(0xb9b5ce));oval(-4.1,26.4,8.2,4.6,c(0xc9c6d9))
                eyes(17.9)
                for x in [-3.2,2.1] {
                    let glasses=NSBezierPath(ovalIn:CGRect(x:x-2.3,y:18.1,width:5,height:4.1))
                    c(0x80485e).setStroke();glasses.lineWidth=0.7;glasses.stroke()
                }
                oval(-2.4,14.9,4.8,1.65,c(0xc16674))
            case .spot:
                let green=c(0xafcf6d)
                oval(-11,2.5,22,13,ink);oval(-10,3.2,20,11.8,green)
                oval(1.5,9,12,10,green)
                shape([(3,16),(2,20),(6,17)],c(0x76a653));shape([(9,16),(12,20),(13,17)],c(0x76a653))
                oval(6.1,13.1,2.0,2.6,ink);oval(10.0,13.4,1.75,2.2,ink)
                for x in [-6.3,-2.3,3.3] { oval(x,8.7,2.3,1.8,c(0x678d58)) }
                for x in [-7.2,3.8] { oval(x+stride.footX(x<0 ? -1:1)*0.4,1,4.7,3.6,green) }
                oval(6.8,9.5,4.1,1.4,red)
            case .strangler:
                coat(c(0x3a7b99),width:16.5)
                head(c(0x87aa7e),width:17.6,height:14)
                box(-8.2,24,16.4,2.7,1.2,c(0x5b7087));box(-7.1,20.5,14.2,2.4,1,c(0x4e6851))
                eyes(19.0)
                path([(-4,16),(-2,16.8),(2,16),(4,16.5)],ink,1.05)
                box(-6,7.3,12,1.8,0.4,c(0xc0ab6b))
            case .kingNeptune:
                coat(c(0x78b7a0),width:16.5)
                head(c(0x93d6b0),width:17.2,height:13.3)
                shape([(-8,23.8),(-7,30),(-4,27),(0,31),(3,27),(7,30),(8,23.8)],gold)
                eyes(18.8)
                shape([(-7,17),(-3,15.7),(0,17),(3,15.7),(7,17),(3.7,11.2),(0,9),(-4,11.6)],c(0xcf635c))
                path([(11,7),(11,25),(8.7,25),(8.7,28)],gold,1.35)
                path([(11,24.6),(13.6,24.6),(13.6,28)],gold,1.35)
            case .kevin:
                coat(c(0xc2b476),width:11.5)
                box(-5.7,10,11.4,18.4,4.8,ink)
                box(-4.9,10.6,9.8,17.1,4.25,c(0x93be67))
                eyes(19.0,2)
                path([(-4,26),(0,29),(4,26.5)],c(0xf1c857),1.3)
                for x in [-3.2,2.6] { oval(x,13,1.1,1.15,c(0x639454)) }
            case .fred:
                coat(c(0x9c773d))
                head(c(0x8eab75),width:16,height:13.6)
                shape([(-7,18),(-12,22.8),(-11,16)],c(0x6b8d6c))
                eyes(18.6)
                path([(-2.6,16),(0.1,15.3),(3.8,16)],ink,0.83)
                box(-3.5,6.4,3.8,2.2,0.65,snow)
            default: break
            }
        }
    }

    func residentSample(_ resident: DockResident, steps: CGFloat, wearScarf: Bool=true) -> NSBitmapImageRep? {
        let width=88, height=104
        guard let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,
                                          hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
              let context=NSGraphicsContext(bitmapImageRep:image) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=context
        context.cgContext.clear(CGRect(x:0,y:0,width:width,height:height))
        pose(44,16,2.3,2.3) { residentSprite(resident,gait:steps,wearScarf:wearScarf) }
        NSGraphicsContext.restoreGraphicsState()
        return image
    }

    private func snowman(_ scale:CGFloat, trim: Bool=false) {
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
            if trim {
                line([CGPoint(x:-5.8,y:24.5),CGPoint(x:5.5,y:24.5)],gold,0.95)
                for x in [-4.5,0,4.5] { oval(x-0.55,35.45,1.10,1.1,gold) }
            }
        }
    }

    struct HotDogIngredient {
        let kind: Int
        let x: CGFloat
        let y: CGFloat
        let depth: CGFloat
        var size: CGFloat { 0.94+0.24*depth }
    }

    static func hotDogCenter(base: CGFloat, scale: CGFloat, width: CGFloat, time: CGFloat) -> CGFloat {
        base+scale*87+min(9,max(0,(490-width)*0.047))+2.0*sin(time*2.05)
    }

    static func hotDogIngredients(at time: CGFloat) -> [HotDogIngredient] {
        (0..<7).map { i in
            let theta=time*1.26+CGFloat(i)*2*CGFloat.pi/7+0.21
            let depth=sin(theta), x=34*cos(theta)
            return HotDogIngredient(kind:i,x:x,y:17.4*depth+x*0.12,depth:depth)
        }.sorted { $0.depth<$1.depth }
    }

    private static func hotDogColor(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,
                blue:CGFloat(hex&255)/255,alpha:1)
    }

    private func hotDogIngredient(_ kind: Int) {
        let c=Self.hotDogColor
        switch kind {
        case 0: // sausage
            box(-5.7,-2.55,11.4,5.1,2.55,c(0x63233e))
            box(-5.1,-1.85,10.2,4.2,2.1,c(0xf25d49))
            line([CGPoint(x:-3.5,y:0.9),CGPoint(x:3.0,y:0.9)],c(0xffa479),0.9)
            line([CGPoint(x:3.6,y:-0.7),CGPoint(x:4.4,y:0.55)],c(0xab3c36),0.7)
        case 1: // tomato cross-section
            oval(-5.4,-3.7,10.8,7.4,c(0x6e2c45))
            oval(-4.6,-2.9,9.2,5.8,c(0xff6559))
            for a in [CGFloat(0),1.60,3.16,4.74] {
                oval(2.4*cos(a)-0.54,1.4*sin(a)-0.42,1.08,0.84,c(0xffd47c))
            }
        case 2: // lettuce
            let leaf=[(-5.5,-1.1),(-4.3,3.3),(-1.9,2.7),(0,4.0),(2.0,2.3),(5.4,2.1),
                      (4.6,-1.1),(2.4,-2.7),(-0.6,-3.4),(-3.5,-3.2)]
            poly(leaf.map{ CGPoint(x:$0.0,y:$0.1) },c(0x21694b))
            poly(leaf.map{ CGPoint(x:$0.0*0.85,y:$0.1*0.80+0.26) },c(0x86da54))
            line([CGPoint(x:-4,y:-1.5),CGPoint(x:0,y:0),CGPoint(x:3.8,y:1.5)],c(0xd7f591),0.73)
        case 3: // pickle
            oval(-5.1,-3.4,10.2,6.8,c(0x286356))
            oval(-4.3,-2.7,8.6,5.4,c(0x9eb451))
            oval(-2.9,-1.8,5.8,3.6,c(0xc7d87b))
            for i in -1...1 { oval(CGFloat(i)*1.55-0.32,-0.43,0.66,0.87,c(0xf5e99e)) }
        case 4: // purple onion
            let ring=NSBezierPath(ovalIn:CGRect(x:-5.1,y:-3.2,width:10.2,height:6.4))
            ring.lineWidth=2.0;c(0x804480).setStroke();ring.stroke()
            ring.lineWidth=1.08;c(0xf4b7f0).setStroke();ring.stroke()
            let inner=NSBezierPath(ovalIn:CGRect(x:-2.8,y:-1.45,width:5.6,height:2.9))
            inner.lineWidth=0.70;c(0xeac1ef).setStroke();inner.stroke()
        case 5: // cheese
            poly([CGPoint(x:-5.0,y:2),CGPoint(x:3.3,y:3.5),CGPoint(x:5.4,y:-0.8),
                  CGPoint(x:-2.6,y:-3.4),CGPoint(x:-5.1,y:-1.1)],c(0x965530))
            poly([CGPoint(x:-4.4,y:1.7),CGPoint(x:3.0,y:2.8),CGPoint(x:4.7,y:-0.6),
                  CGPoint(x:-2.5,y:-2.6),CGPoint(x:-4.5,y:-0.9)],c(0xffc94c))
            oval(-2.7,-1.15,1.9,1.3,c(0xd78a33));oval(1.3,-0.15,1.5,1.02,c(0xeaa43a))
        default: // toasted sesame bun
            box(-5.1,-2.85,10.2,5.7,2.3,c(0x985030))
            box(-4.5,-1.65,9,4.6,2.02,c(0xffc477))
            for i in -1...1 { oval(CGFloat(i)*2.3-0.54,0.30,1.08,0.66,snow) }
        }
    }

    private func floatingHotDog(at time: CGFloat, burger: Bool = false) {
        let c=Self.hotDogColor
        let warmth=0.5+0.5*sin(time*2.50)
        let amber=c(0xffa329)
        let cream=c(0xffea98)
        if let g=NSGraphicsContext.current?.cgContext,
           let glow=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                               colors:[amber.withAlphaComponent(0.51+0.17*warmth).cgColor,
                                       amber.withAlphaComponent(0.17).cgColor,
                                       amber.withAlphaComponent(0).cgColor] as CFArray,locations:[0,0.50,1]) {
            g.drawRadialGradient(glow,startCenter:.zero,startRadius:4,endCenter:.zero,endRadius:34+warmth*3,options:[])
        }
        let ring=NSBezierPath(ovalIn:CGRect(x:-34,y:-17.4,width:68,height:34.8))
        ring.setLineDash([1.25,3.2],count:2,phase:time*4)
        ring.lineWidth=0.66
        cream.withAlphaComponent(0.47).setStroke()
        pose(0,0,angle:7) { ring.stroke() }
        let orbit=Self.hotDogIngredients(at:time)
        func satellite(_ p: HotDogIngredient) {
            let lean=16*sin(time*1.5+CGFloat(p.kind)*0.92)
            pose(p.x,p.y,p.size,p.size,angle:lean) {
                if burger && p.kind==0 {
                    box(-5.3,-2.45,10.6,4.90,2,c(0x663823))
                    box(-4.65,-1.8,9.3,2.55,1.15,c(0xb76e48))
                    line([CGPoint(x:-3,y:0.7),CGPoint(x:3.5,y:0.7)],c(0xd48c5d),0.68)
                } else { hotDogIngredient(p.kind) }
            }
        }
        for item in orbit where item.depth<0 { satellite(item) }
        if burger {
            pose(0,-6,2.05,1.83,angle:4.6*sin(time*1.45)) { miniatureBurger() }
        } else {
        pose(0,0,angle:13+3.8*sin(time*1.44)) {
            // Back bun, grilled sausage, and then the front fold partially covering it.
            box(-23,-7,46,14,6.5,c(0x743749))
            box(-22,-5.7,44,13,6.2,c(0xe18739))
            box(-20,-3.9,40,10.5,5.2,c(0xffc275))
            box(-23,-1.1,46,8.3,4.0,c(0x883847))
            box(-22,-0.15,44,7,3.45,c(0xf8694f))
            line([CGPoint(x:-20,y:4),CGPoint(x:-18,y:5.6),CGPoint(x:18.5,y:5.6)],c(0xffac81),1.08)
            let mustard=NSBezierPath(); mustard.move(to:CGPoint(x:-18.5,y:2.55))
            for n in 0..<7 {
                let x=CGFloat(n)*5.3-18.5
                mustard.curve(to:CGPoint(x:x+5.3,y:2.55),controlPoint1:CGPoint(x:x+1.55,y:n%2==0 ? 6.1 : -0.1),
                              controlPoint2:CGPoint(x:x+4,y:n%2==0 ? 6.1 : -0.1))
            }
            mustard.lineWidth=1.7;mustard.lineCapStyle = .round;cream.setStroke();mustard.stroke()
            box(-22,-7.2,43,7.3,3.6,c(0xcb6f38))
            box(-21,-5.9,41.5,6.35,3.1,c(0xffb65e))
            line([CGPoint(x:-18.5,y:-2),CGPoint(x:16,y:-2)],c(0xffdc96),0.73)
            for i in 0..<8 {
                let x=CGFloat(i)*4.65-16.5
                oval(x,-4.8+CGFloat(i%3)*0.68,1.32,0.64,cream)
            }
        }
        }
        for item in orbit where item.depth>=0 { satellite(item) }
        for i in 0..<4 {
            let j=CGFloat(i), f=0.55+0.45*sin(time*3.4+j*1.85)
            let x=[CGFloat(-32),29,-18,16][i],y=[CGFloat(15),18,-17,-20][i]
            let r=0.7+2.5*f
            line([CGPoint(x:x-r,y:y),CGPoint(x:x+r,y:y)],cream.withAlphaComponent(0.47+f*0.48),0.70)
            line([CGPoint(x:x,y:y-r),CGPoint(x:x,y:y+r)],cream.withAlphaComponent(0.47+f*0.48),0.75)
        }
    }

    struct JuggleProp {
        let kind: Int
        let x: CGFloat
        let y: CGFloat
        let depth: CGFloat
        let angle: CGFloat
    }

    static let jugglingActLength: CGFloat = 5.0
    static func jugglingAct(at time: CGFloat) -> Int {
        Int(max(0,time)/jugglingActLength)%3
    }
    static func jugglerCenter(base: CGFloat, scale: CGFloat, time: CGFloat) -> CGFloat {
        base+scale*99+1.8*sin(time*2.8)
    }
    static func jugglingProps(at time: CGFloat) -> [JuggleProp] {
        let act=jugglingAct(at:time)
        let elapsed=time.truncatingRemainder(dividingBy:jugglingActLength)
        let blend=min(1,max(0,elapsed/0.62))
        let ease=blend*blend*(3-2*blend)
        func position(_ mode: Int,_ theta: CGFloat) -> CGPoint {
            switch mode {
            case 0: return CGPoint(x:27*cos(theta),y:5+18*sin(theta)+8*abs(sin(theta)))
            case 1: return CGPoint(x:31*cos(theta),y:7+19*sin(2*theta)+3*cos(theta))
            default: return CGPoint(x:28*cos(theta),y:7+22*sin(theta)+4*cos(2*theta))
            }
        }
        return (0..<3).map { i in
            let p=time*2.5+CGFloat(i)*2*CGFloat.pi/3
            let old=position((act+2)%3,p), new=position(act,p)
            return JuggleProp(kind:i,x:old.x+(new.x-old.x)*ease,y:old.y+(new.y-old.y)*ease,
                              depth:sin(p),angle:time*215+CGFloat(i)*33)
        }.sorted { $0.depth<$1.depth }
    }

    private func jugglingFruit(_ kind: Int) {
        let c=Self.hotDogColor
        let tint=[c(0xee4960),c(0x5bcbff),c(0xedaa52)][kind]
        oval(-8.5,-8.5,17,17,tint.withAlphaComponent(0.16))
        oval(-6.4,-6.4,12.8,12.8,tint.withAlphaComponent(0.23))
        switch kind {
        case 0:
            oval(-5.8,-5.4,8.2,9.9,c(0x9b3655));oval(-2.35,-5.3,8.2,9.8,c(0x9b3655))
            oval(-4.9,-4.7,7.9,8.9,c(0xff615c));oval(-1.7,-4.6,6.9,8.7,c(0xf34055))
            oval(-3.8,0.2,2.25,1.68,c(0xffbbb3))
            line([CGPoint(x:-0.5,y:3.5),CGPoint(x:0.5,y:6)],c(0x98624b),1)
            oval(0.3,4.2,3.7,2.15,c(0xade760))
        case 1:
            let points=(0..<10).map { i -> CGPoint in
                let phase=CGFloat(i)*CGFloat.pi/5+CGFloat.pi/2
                let r:CGFloat=i%2==0 ? 5.9 : 2.4
                return CGPoint(x:r*cos(phase),y:r*sin(phase))
            }
            poly(points,c(0x307eb5))
            poly(points.map { CGPoint(x:$0.x*0.81,y:$0.y*0.81) },c(0x88e2ff))
            oval(-1.6,-1.5,2.5,2.8,c(0xc8f3fd))
        default:
            oval(-4.3,-5.35,8.6,9.0,c(0x9e653d));oval(-3.55,-4.6,7.1,7.9,c(0xffbf61))
            line([CGPoint(x:-2.7,y:-0.5),CGPoint(x:2.0,y:-3.2)],c(0xbd7836),0.63)
            line([CGPoint(x:-2.1,y:-3.3),CGPoint(x:2.7,y:0.3)],c(0xbd7836),0.63)
            poly([CGPoint(x:-2,y:2),CGPoint(x:-4,y:6),CGPoint(x:-0.8,y:4.5),CGPoint(x:0.7,y:7),
                  CGPoint(x:2,y:4),CGPoint(x:3.8,y:5.7),CGPoint(x:2.2,y:2)],c(0x80d97b))
        }
    }

    private func jugglingSponge(at time: CGFloat) {
        let c=Self.hotDogColor
        let amber=c(0xffbb48)
        let butter=c(0xffe875)
        let act=Self.jugglingAct(at:time)
        let t=time.truncatingRemainder(dividingBy:Self.jugglingActLength)
        let bow=sin(time*2.5), spring=abs(sin(time*4.1))
        let p=min(1,max(0,(t-1.25)/2.5))
        let turn=act==2 ? 360*p*p*(3-2*p) : 0
        let narrow=act==1 ? 0.72+0.28*abs(cos(t*3.4)) : 1
        let props=Self.jugglingProps(at:time)
        let loop=NSBezierPath(ovalIn:CGRect(x:-29,y:-14,width:58,height:37))
        loop.setLineDash([0.9,3.3],count:2,phase:time*5)
        loop.lineWidth=0.61
        c(0xffc777).withAlphaComponent(0.48).setStroke()
        pose(0,0,angle:act==1 ? -10 : 9) { loop.stroke() }
        func draw(_ prop: JuggleProp) {
            let k=0.91+0.15*prop.depth
            pose(prop.x,prop.y,k,k,angle:prop.angle) { jugglingFruit(prop.kind) }
        }
        for prop in props where prop.depth<0 { draw(prop) }
        pose(0,1.7*spring,narrow,1,angle:turn+10*bow) {
            for i in [-1.0,1.0] {
                let elbow=i*13.0
                let hand=i*(16.5+1.7*cos(time*4.1+i))
                let lift=3.0+8.2*sin(time*4.6+i*1.54)
                let arm=[CGPoint(x:i*8.4,y:-3),CGPoint(x:elbow,y:-1+lift*0.3),CGPoint(x:hand,y:lift)]
                line(arm,c(0x795848),2.7);line(arm,butter,1.65)
                oval(hand-1.9,lift-1.8,3.8,3.6,butter)
                let kick=2.8*sin(time*4.1+i*1.52)
                let leg=[CGPoint(x:i*4.2,y:-12),CGPoint(x:i*6.4,y:-17+kick)]
                line(leg,butter,1.8)
                oval(i*6.4-2.4,-18.8+kick,5.4,2.9,ink)
            }
            box(-10.3,-13,20.6,23,3.2,ink)
            box(-9.2,-11.9,18.4,20.9,2.9,c(0xffd849))
            box(-9.2,-11.8,18.4,4.7,1,c(0xa36947))
            box(-9.2,-7.1,18.4,2.85,0.6,c(0xfff4d4))
            poly([CGPoint(x:-1.45,y:-5.1),CGPoint(x:1.65,y:-5.1),CGPoint(x:0,y:-10.5)],c(0xdb4658))
            for (x,y) in [(-7.0,5.8),(6.5,6.0),(-7.6,-3.8),(6.8,-3.9)] {
                oval(x-0.75,y-0.8,1.5,1.61,c(0xd6af48))
            }
            for x in [-3.5,3.5] {
                oval(x-2.8,0.05,5.6,6.75,ink)
                oval(x-2.35,0.56,4.7,5.89,c(0xfff6d7))
                let look=0.7*bow
                oval(x-0.68+look,1.9,2.1,2.67,c(0x448dc9))
                oval(x-0.12+look,2.34,1.08,1.78,ink)
            }
            oval(-3.9,-4.45,7.8,3.7,c(0x723444))
            box(-2.7,-2.3,2.1,1.27,0.24,c(0xfff8e5));box(0.52,-2.3,2.1,1.27,0.24,c(0xfff8e5))
            line([CGPoint(x:-9,y:8.2),CGPoint(x:-5.3,y:9.2),CGPoint(x:4,y:9.2)],
                 amber.withAlphaComponent(0.95),0.85)
        }
        for prop in props where prop.depth>=0 { draw(prop) }
        for i in 0..<3 {
            let a=time*1.7+CGFloat(i)*2.094
            let x=32*cos(a),y=19*sin(a)+6
            let r=1.1+1.2*max(0,sin(a*2))
            let glow=c(0xffd18a).withAlphaComponent(0.72)
            line([CGPoint(x:x-r,y:y),CGPoint(x:x+r,y:y)],glow,0.68)
            line([CGPoint(x:x,y:y-r),CGPoint(x:x,y:y+r)],glow,0.68)
        }
    }

    static let squidRoofShift: CGFloat = -24
    static func squidRoofCenter(base: CGFloat, scale: CGFloat, time: CGFloat) -> CGFloat {
        base+scale*87+1.65*sin(time*1.72)
    }

    struct SquidBubble {
        let x: CGFloat
        let y: CGFloat
        let radius: CGFloat
        let opacity: CGFloat
        let pop: CGFloat
    }

    static func squidBubbles(at time: CGFloat) -> [SquidBubble] {
        let period:CGFloat=4.45
        let local=time+1.20
        return [CGFloat(0.26),0.99,1.54].enumerated().compactMap { i,slot in
            let age=local-slot-period*floor((local-slot)/period)
            let flight:CGFloat=[1.62,1.96,2.28][i]
            guard age<=flight+0.32 else { return nil }
            let f=max(0,min(1,(age-0.25)/(flight-0.25)))
            let grow=min(1,age/0.39)
            let r=1.55+CGFloat(i)*0.68+grow*(1.25+CGFloat(i)*0.52)+0.95*f
            let x = -17.0-28*f-8*f*f+1.44*sin(f*10+CGFloat(i))*f
            let y=2.3+23.0*f+4.0*f*f+1.25*sin(f*9)*f
            let pop=max(0,(age-flight)/0.32)
            return SquidBubble(x:x,y:y,radius:r,opacity:pop>0 ? (1-pop)*0.82 : min(1,0.32+4*age),pop:pop)
        }
    }

    private func squidBlowingBubbles(at time: CGFloat) {
        let c=Self.hotDogColor
        let jade=c(0x8bbeb4), shade=c(0x558681), shine=c(0xd6fff2), polo=c(0xab713e)
        let eye=c(0xffe9a9), iris=c(0x863648), wand=c(0xf1b381)
        let phase=(time+1.20).truncatingRemainder(dividingBy:4.45)
        let puff: CGFloat = [CGFloat(0.26),0.99,1.54].map { max(0,1-abs(phase-$0-0.10)/0.28) }.max() ?? 0
        let halo=0.5+0.5*sin(time*2.1)
        if let g=NSGraphicsContext.current?.cgContext,
           let glow=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                               colors:[c(0x6ef1df).withAlphaComponent(0.51+0.12*halo).cgColor,
                                       c(0x88f5e5).withAlphaComponent(0.20).cgColor,
                                       c(0x88f5e5).withAlphaComponent(0).cgColor] as CFArray,
                               locations:[0,0.53,1]) {
            let center=CGPoint(x:0,y:7)
            g.drawRadialGradient(glow,startCenter:center,startRadius:6,endCenter:center,endRadius:29+2*halo,options:[])
        }

        func contour(_ path:NSBezierPath, fill:NSColor, stroke:NSColor=NSColor(srgbRed:0.15,green:0.22,blue:0.24,alpha:1), width:CGFloat=1.12) {
            fill.setFill(); path.fill()
            stroke.setStroke(); path.lineWidth=width; path.stroke()
        }
        for i in [0,3,1,2] {
            let j=CGFloat(i)
            let x=j*4.5-6.4
            let curl=1.15*sin(time*2.55+j*1.28)
            let leg=NSBezierPath()
            leg.move(to:CGPoint(x:x*0.54,y:-11))
            leg.curve(to:CGPoint(x:x+curl,y:-21),controlPoint1:CGPoint(x:x*0.55,y:-15),controlPoint2:CGPoint(x:x*0.68,y:-22))
            leg.curve(to:CGPoint(x:x+curl+2.34,y:-20.3),controlPoint1:CGPoint(x:x+0.96+curl,y:-20.8),controlPoint2:CGPoint(x:x+1.35+curl,y:-19.3))
            leg.lineCapStyle = .round
            ink.setStroke();leg.lineWidth=3.45;leg.stroke()
            (i==0 || i==3 ? shade : jade).setStroke();leg.lineWidth=2.28;leg.stroke()
        }
        let shirt=NSBezierPath()
        shirt.move(to:CGPoint(x:-4.8,y:0))
        shirt.curve(to:CGPoint(x:-9,y:-6),controlPoint1:CGPoint(x:-7.8,y:-1),controlPoint2:CGPoint(x:-8.6,y:-3))
        shirt.line(to:CGPoint(x:-6,y:-8));shirt.line(to:CGPoint(x:-5.6,y:-13))
        shirt.curve(to:CGPoint(x:7.1,y:-12.8),controlPoint1:CGPoint(x:-1.5,y:-14),controlPoint2:CGPoint(x:3,y:-14))
        shirt.line(to:CGPoint(x:7.45,y:-7.8));shirt.line(to:CGPoint(x:9.55,y:-6.4))
        shirt.curve(to:CGPoint(x:3.2,y:0.85),controlPoint1:CGPoint(x:8.5,y:-2),controlPoint2:CGPoint(x:6.8,y:-0.25))
        shirt.close()
        contour(shirt,fill:polo)
        poly([CGPoint(x:-5,y:-1.15),CGPoint(x:-2.3,y:-4.65),CGPoint(x:0.05,y:-2.15),CGPoint(x:2.7,y:-4.44),CGPoint(x:5.1,y:-0.88)],c(0xdca06a))
        line([CGPoint(x:0.05,y:-2.7),CGPoint(x:0.48,y:-7)],c(0x704529),0.72)
        oval(0.1,-5.9,1.01,1.01,c(0xe7b67e))
        let rest=[CGPoint(x:7.6,y:-6.3),CGPoint(x:10.7,y:-10.3),CGPoint(x:9.1,y:-13.3)]
        line(rest,ink,3.45);line(rest,jade,2.36)
        let reach=0.38*puff
        let front=[CGPoint(x:-7.25,y:-5.8),CGPoint(x:-11.4,y:-7.95+reach),CGPoint(x:-14.45,y:-3.0)]
        line(front,ink,3.7);line(front,jade,2.53)
        line([CGPoint(x:-13.95,y:-4.0),CGPoint(x:-16.8,y:0.22)],c(0x634547),2.2)
        line([CGPoint(x:-13.95,y:-4.0),CGPoint(x:-16.8,y:0.22)],wand,1.27)
        let hole=NSBezierPath(ovalIn:CGRect(x:-19.58,y:-0.53,width:5.15,height:5.75))
        hole.lineWidth=0.92;wand.setStroke();hole.stroke()
        oval(-15.7,-4.32,2.53,2.86,jade)

        // Character silhouette: broad, domed head; narrow chin; deep-set eyelids.
        let head=NSBezierPath()
        head.move(to:CGPoint(x:-4.8,y:1))
        head.curve(to:CGPoint(x:-14.8,y:12.7),controlPoint1:CGPoint(x:-11,y:2),controlPoint2:CGPoint(x:-14.7,y:6.1))
        head.curve(to:CGPoint(x:-2.5,y:25),controlPoint1:CGPoint(x:-15.3,y:20.7),controlPoint2:CGPoint(x:-10.2,y:24.4))
        head.curve(to:CGPoint(x:13.4,y:15.4),controlPoint1:CGPoint(x:6.75,y:26),controlPoint2:CGPoint(x:13.95,y:22.4))
        head.curve(to:CGPoint(x:5.75,y:3.35),controlPoint1:CGPoint(x:13.02,y:8.48),controlPoint2:CGPoint(x:9.0,y:5.46))
        head.curve(to:CGPoint(x:-4.8,y:1),controlPoint1:CGPoint(x:3.4,y:0.65),controlPoint2:CGPoint(x:-0.02,y:-1.65))
        head.close()
        contour(head,fill:jade,width:1.38)
        if let g=NSGraphicsContext.current?.cgContext,
           let volume=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                colors:[shine.withAlphaComponent(0.83).cgColor,jade.withAlphaComponent(0).cgColor] as CFArray,locations:[0,1]) {
            g.saveGState();head.addClip()
            let point=CGPoint(x:-6.2,y:24.4)
            g.drawRadialGradient(volume,startCenter:point,startRadius:0,endCenter:point,endRadius:19,options:[])
            g.restoreGState()
        }
        for (x,y) in [(-8.2,20.2),(-4.7,21.6),(-1.2,22.0),(2.2,21.6),(5.2,20.2)] {
            oval(x-0.64,y-0.52,1.35,0.98,shade.withAlphaComponent(0.78))
        }
        let blinkAge=(time+2.3).truncatingRemainder(dividingBy:5.7)
        let blink=max(0,1-abs(blinkAge-0.13)/0.13)
        func eyelid(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) {
            let socket=NSBezierPath(ovalIn:CGRect(x:x,y:y,width:w,height:h))
            contour(socket,fill:eye,width:0.84)
            guard let g=NSGraphicsContext.current?.cgContext else { return }
            g.saveGState();socket.addClip()
            box(x+w*0.30-puff*0.44,y+1.4,w*0.30,h*0.52,0.75,iris)
            oval(x+w*0.34-puff*0.44,y+h*0.40,0.90,1.2,c(0xffdfbc).withAlphaComponent(0.76))
            let edge=y+h*(0.62-0.56*blink)
            let lid=NSBezierPath()
            lid.move(to:CGPoint(x:x-0.2,y:edge-0.65))
            lid.curve(to:CGPoint(x:x+w+0.2,y:edge+0.72),controlPoint1:CGPoint(x:x+w*0.42,y:edge-0.89),controlPoint2:CGPoint(x:x+w*0.73,y:edge+0.02))
            lid.line(to:CGPoint(x:x+w+0.3,y:y+h+0.5));lid.line(to:CGPoint(x:x-0.3,y:y+h+0.5))
            lid.close()
            contour(lid,fill:jade,stroke:shade,width:0.80)
            g.restoreGState()
        }
        eyelid(-10.87,5.5,7.65,11.78)
        eyelid(-3.99,5.6,8.5,12.20)
        let nose=NSBezierPath()
        nose.move(to:CGPoint(x:-4.57,y:10.4))
        nose.curve(to:CGPoint(x:-11.4,y:0.5),controlPoint1:CGPoint(x:-8.45,y:10.2),controlPoint2:CGPoint(x:-8.33,y:2.96))
        nose.curve(to:CGPoint(x:-10.11,y:-2.37),controlPoint1:CGPoint(x:-13.23,y:-1.0),controlPoint2:CGPoint(x:-12.04,y:-2.7))
        nose.curve(to:CGPoint(x:-3.02,y:7.8),controlPoint1:CGPoint(x:-4.5,y:-2.26),controlPoint2:CGPoint(x:-3.96,y:3.3))
        nose.close()
        contour(nose,fill:c(0x9dd0c2),stroke:shade,width:0.88)
        line([CGPoint(x:-8.4,y:5.3),CGPoint(x:-9.23,y:2.75),CGPoint(x:-10.13,y:1.43)],shine.withAlphaComponent(0.66),0.90)
        oval(-13.2-puff*0.65,0.67,4.15+puff*1.18,3.45+puff*0.28,jade)
        oval(-12.93-puff*0.59,1.19,1.48+puff*0.67,1.24+puff*0.65,ink)
        line([CGPoint(x:-7.4,y:0.25),CGPoint(x:-5.1,y:-0.03),CGPoint(x:-2.25,y:1.05)],shade,0.69)
        if puff>0.06 {
            line([CGPoint(x:-13.2,y:2.2),CGPoint(x:-15.13,y:2.45)],shine.withAlphaComponent(puff*0.67),0.61)
        }
        for i in 0..<3 {
            let j=CGFloat(i)
            let a=time*0.66+j*2.094
            let x=cos(a)*24.3,y=9+sin(a)*22.4
            let r=0.9+0.62*max(0,sin(time*3+j))
            let mist=shine.withAlphaComponent(0.49+0.22*halo)
            line([CGPoint(x:x-r,y:y),CGPoint(x:x+r,y:y)],mist,0.70)
            line([CGPoint(x:x,y:y-r),CGPoint(x:x,y:y+r)],mist,0.70)
        }

        for (i,b) in Self.squidBubbles(at:time).enumerated() {
            if b.pop>0 {
                for j in 0..<5 {
                    let angle=CGFloat(j)*2*CGFloat.pi/5+CGFloat(i)*0.45
                    let r=b.radius*(0.90+0.72*b.pop)
                    let x=b.x+cos(angle)*r,y=b.y+sin(angle)*r
                    oval(x-0.63,y-0.63,1.26,1.26,shine.withAlphaComponent(b.opacity))
                }
                continue
            }
            let bubble=NSBezierPath(ovalIn:CGRect(x:b.x-b.radius,y:b.y-b.radius,width:b.radius*2,height:b.radius*2))
            c(0x71c5d4).withAlphaComponent(0.15*b.opacity).setFill();bubble.fill()
            bubble.lineWidth=1.00; c(0xa0ece6).withAlphaComponent(b.opacity*0.86).setStroke();bubble.stroke()
            oval(b.x-b.radius*0.58,b.y+b.radius*0.30,b.radius*0.52,b.radius*0.23,shine.withAlphaComponent(b.opacity))
            oval(b.x+b.radius*0.28,b.y-b.radius*0.57,b.radius*0.37,b.radius*0.19,c(0xfbd0e2).withAlphaComponent(b.opacity*0.75))
        }
    }

    static func sandyMedallionCenter(base: CGFloat, scale: CGFloat, width: CGFloat, time: CGFloat) -> CGFloat {
        base+scale*82+min(8,max(0,(500-width)*0.042))+2.2*sin(time*1.65)
    }

    private func sandyWithVacuum(at time: CGFloat, gait: CGFloat, walks: Bool) {
        let c=Self.hotDogColor
        let teal=c(0x84e6d8), mist=c(0xc7f6ea), suit=c(0xf1fbec)
        let fur=c(0xc88255), darkFur=c(0x9c5d48), cream=c(0xffd7a7), pink=c(0xef7da9)
        let p=0.5+0.5*sin(time*2.10)
        if let g=NSGraphicsContext.current?.cgContext,
           let glow=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                               colors:[teal.withAlphaComponent(0.48+0.14*p).cgColor,
                                       teal.withAlphaComponent(0.19).cgColor,
                                       teal.withAlphaComponent(0).cgColor] as CFArray,locations:[0,0.51,1]) {
            g.drawRadialGradient(glow,startCenter:CGPoint(x:0,y:2),startRadius:5.0,endCenter:CGPoint(x:0,y:2),
                                 endRadius:28+2*p,options:[])
        }
        pose(0,0,angle:walks ? 0 : 2.4*sin(time*1.65)) {
            let tail=NSBezierPath()
            tail.move(to:CGPoint(x:-7,y:-10))
            tail.curve(to:CGPoint(x:-20,y:-9),controlPoint1:CGPoint(x:-11,y:-17),controlPoint2:CGPoint(x:-20,y:-16))
            tail.curve(to:CGPoint(x:-13,y:4),controlPoint1:CGPoint(x:-23,y:-3),controlPoint2:CGPoint(x:-20,y:7))
            tail.curve(to:CGPoint(x:-11,y:-6),controlPoint1:CGPoint(x:-10,y:2),controlPoint2:CGPoint(x:-17,y:-7))
            tail.close();darkFur.setFill();tail.fill();ink.setStroke();tail.lineWidth=1.37;tail.stroke()
            line([CGPoint(x:-19,y:-6),CGPoint(x:-17,y:-1),CGPoint(x:-14,y:1)],fur,1.4)
            box(-9.6,-14.9,19.2,13.4,5.2,ink)
            box(-8.5,-13.75,17,11.4,4.15,suit)
            for (i,foot) in [-5.1,1.9].enumerated() {
                let swing=walks ? sin(gait+CGFloat(i)*CGFloat.pi) : 0
                let x=foot+2.2*swing,h=max(0,swing)*2.2
                box(x,-18.6+h,4.1,6.4,1.35,ink)
                box(x+0.45,-17.6+h,3.2,4.6,0.91,c(0xc1dfde))
                box(x-0.22,-18.0+h,4.8,2.0,0.77,c(0x804f69))
            }
            // Canister, flexible hose, metal wand and a bright teal nozzle.
            box(-15.9,-15.8,8.8,10.6,2.2,ink)
            box(-15,-14.8,7.1,8.5,1.7,c(0x33968e))
            box(-14.3,-10,5.5,2.2,1,c(0x8ae4cb))
            let hose=NSBezierPath()
            hose.move(to:CGPoint(x:-11,y:-7))
            hose.curve(to:CGPoint(x:15,y:-8),controlPoint1:CGPoint(x:-12,y:-21),controlPoint2:CGPoint(x:11,y:-16))
            ink.setStroke();hose.lineWidth=3;hose.stroke()
            c(0x577c86).setStroke();hose.lineWidth=1.4;hose.stroke()
            let wand=[CGPoint(x:14,y:-7),CGPoint(x:24.7,y:-16.7)]
            line(wand,ink,4.1);line(wand,c(0xc9ddda),2.5)
            box(22.3,-18.1,7.3,3.1,1.2,ink)
            box(23.0,-17.4,6.0,1.7,0.8,c(0x82e4cc))
            let arm=[CGPoint(x:6.5,y:-6),CGPoint(x:10.9,y:-7),CGPoint(x:15.2,y:-7)]
            line(arm,ink,4.05);line(arm,suit,2.80)
            oval(12.5,-8.7,4.9,4.6,suit)
            line([CGPoint(x:-6.1,y:-6),CGPoint(x:-10.9,y:-8.2),CGPoint(x:-11.5,y:-10.2)],suit,3.1)
            oval(-4.0,-10.1,4.7,4.4,c(0xf0b643))
            line([CGPoint(x:-2.8,y:-8.8),CGPoint(x:-1.4,y:-7.1),CGPoint(x:-0.6,y:-8.5)],darkFur,0.73)
            oval(-12.25,-4.4,24.5,25.15,ink)
            oval(-11.23,-3.4,22.46,23.2,c(0x70bbb7))
            oval(-10.35,-2.6,20.7,21.48,c(0xbde7dc))
            for x in [-5.5,4.3] {
                oval(x-2.4,11.8,4.8,5.4,darkFur)
                oval(x-1.40,13.1,2.8,3.2,pink.withAlphaComponent(0.78))
            }
            oval(-7.35,1.1,14.7,14.8,fur)
            oval(-6.05,1.9,12.1,7.8,cream)
            for x in [-3.1,3.1] {
                oval(x-2.27,7.1,4.54,5.78,ink)
                oval(x-1.87,7.55,3.74,4.95,suit)
                oval(x-0.29,8.47,1.54,2.43,ink)
            }
            oval(-1.15,6.15,2.30,1.33,darkFur)
            line([CGPoint(x:-3.7,y:6.0),CGPoint(x:0,y:3.98),CGPoint(x:3.9,y:6.2)],ink,0.78)
            box(-0.82,4.0,1.65,1.5,0.35,suit)
            line([CGPoint(x:-8.8,y:10.9),CGPoint(x:-7.7,y:14.1),CGPoint(x:-4.6,y:16.9)],suit.withAlphaComponent(0.90),1.27)
            oval(-8.98,8.57,1.08,1.63,suit)
            box(-7.6,-4.45,15.2,3.05,1.21,c(0x688fa0))
            box(-6.8,-3.85,13.6,1.09,0.48,mist)
            // Pink flower attached to the glass helmet.
            for i in 0..<5 {
                let a=CGFloat(i)*2*CGFloat.pi/5
                oval(8.3+2.42*cos(a)-1.51,15.9+2.42*sin(a)-1.51,3.02,3.02,pink)
            }
            oval(7.25,14.83,2.10,2.12,cream)
        }
        for i in 0..<4 {
            let j=CGFloat(i)
            let a=time*0.72+j*1.57
            let x=cos(a)*23.5,y=sin(a)*20.2
            let size=1.35+0.86*max(0,sin(time*3+j))
            let color=mist.withAlphaComponent(0.59+0.19*p)
            line([CGPoint(x:x-size,y:y),CGPoint(x:x+size,y:y)],color,0.73)
            line([CGPoint(x:x,y:y-size),CGPoint(x:x,y:y+size)],color,0.75)
        }
    }

    private func paintSandy(base: CGFloat, snowHeight: (CGFloat)->CGFloat) {
        let w=bounds.width
        let p=sandyPose
        let scale=sandySpriteScale+(sandyBuildingScale-sandySpriteScale)*p.lift
        let roof=Self.sandyMedallionCenter(base:base,scale:sandyBuildingScale,width:w,time:weatherTime)
        let fraction=min(1,max(0,p.x/w))
        let evade=p.walks ? sandyVehicleClearance(at:p.x) : 0
        let snow=base+snowHeight(fraction)
        let groundCenter=snow+18.6*scale
        let y=groundCenter+(roof-groundCenter)*p.lift+evade
        let nozzle=CGPoint(x:p.x+p.facing*27*scale,y:y-16.2*scale)
        let time=weatherTime
        pose(p.x,y,p.facing*scale,scale) {
            sandyWithVacuum(at:time,gait:p.gait,walks:p.walks && evade<5)
        }
        let index=Int(time/DockSandyRoute.ambientInterval)
        // Never more than two floating leaves in this local effect, plus one actual ground pickup.
        for id in max(0,index-1)...index {
            let u=(time-CGFloat(id)*DockSandyRoute.ambientInterval)/DockSandyRoute.ambientLifetime
            guard u>=0,u<1 else { continue }
            let remaining=1-u*u
            let swirl=sin(u*6.6+CGFloat(id%5))*5*remaining
            let dx=p.facing*(14+CGFloat(id%3)*4)*remaining
            let dy=(7+CGFloat(id%4)*3)*remaining
            drawMapleLeaf(.init(position:CGPoint(x:nozzle.x+dx,y:nozzle.y+dy+swirl),
                angle:CGFloat(id%5)*31+u*170,scale:scale*(0.85-0.55*u),
                opacity:min(1,u*9)*(1-pow(u,5)),tint:id%3))
        }
        if let pick=sandyLeaf {
            let k=min(1,max(0,(time-pick.born)/DockSandyRoute.flightTime))
            let u=k*k
            let x=pick.leaf.fraction*w, startY=base+snowHeight(pick.leaf.fraction)+1.1
            drawMapleLeaf(.init(position:CGPoint(x:x+(nozzle.x-x)*u,y:startY+(nozzle.y-startY)*u+17*sin(k*CGFloat.pi)),
                angle:pick.leaf.tilt+230*k,scale:pick.leaf.scale*(1-0.73*u),opacity:1-pow(k,6),tint:pick.leaf.tint))
        }
    }

    static func moneyBagCenter(base: CGFloat, scale: CGFloat, time: CGFloat) -> CGFloat {
        base+scale*74+sin(time*2.3)*2.2
    }

    private func moneyBag(at time: CGFloat) {
        let pulse=0.5+0.5*sin(time*2.45)
        let amber=NSColor(srgbRed:1,green:0.69,blue:0.16,alpha:1)
        let pale=NSColor(srgbRed:1,green:0.91,blue:0.53,alpha:1)
        // A radial falloff preserves legibility without a big flat yellow disk.
        if let g=NSGraphicsContext.current?.cgContext,
           let gradient=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                colors:[amber.withAlphaComponent(0.70+0.20*pulse).cgColor,
                        amber.withAlphaComponent(0.24).cgColor,
                        amber.withAlphaComponent(0).cgColor] as CFArray,locations:[0,0.48,1]) {
            g.drawRadialGradient(gradient,startCenter:.zero,startRadius:3,endCenter:.zero,
                                 endRadius:26+pulse*4,options:[])
        }
        let knot=[CGPoint(x:-7,y:13),CGPoint(x:-4,y:7),CGPoint(x:5,y:7),
                  CGPoint(x:7,y:13.5),CGPoint(x:2,y:12),CGPoint(x:-2,y:14)]
        poly(knot,ink)
        poly([CGPoint(x:-5.4,y:12.1),CGPoint(x:-3.6,y:7.7),CGPoint(x:4,y:7.7),
              CGPoint(x:5.8,y:12.4),CGPoint(x:1.8,y:11.2),CGPoint(x:-2.2,y:13)],amber)
        let pouch=NSBezierPath()
        pouch.move(to:CGPoint(x:-4.2,y:7.4))
        pouch.curve(to:CGPoint(x:-10.1,y:-2.8),controlPoint1:CGPoint(x:-5.8,y:4.5),
                    controlPoint2:CGPoint(x:-10.1,y:1.6))
        pouch.curve(to:CGPoint(x:0,y:-9.6),controlPoint1:CGPoint(x:-10.6,y:-7.4),
                    controlPoint2:CGPoint(x:-6.4,y:-9.6))
        pouch.curve(to:CGPoint(x:10.1,y:-2.8),controlPoint1:CGPoint(x:6.4,y:-9.6),
                    controlPoint2:CGPoint(x:10.6,y:-7.4))
        pouch.curve(to:CGPoint(x:4.2,y:7.4),controlPoint1:CGPoint(x:10.1,y:1.6),
                    controlPoint2:CGPoint(x:5.8,y:4.5))
        pouch.close()
        amber.setFill(); pouch.fill()
        ink.setStroke(); pouch.lineWidth=1.35; pouch.stroke()
        oval(-6.8,-4,12,10,pale.withAlphaComponent(0.66))
        line([CGPoint(x:-5,y:7.0),CGPoint(x:5,y:7.0)],ink,1.7)
        line([CGPoint(x:-4.3,y:7.25),CGPoint(x:4.6,y:7.25)],pale,0.85)
        drawLettering(DockLettering.currencyPath, color: NSColor(srgbRed:0.34,green:0.18,blue:0.08,alpha:1), width: 1.25)
        for i in 0..<4 {
            let v=CGFloat(i)
            let a=time*0.55+v*1.57,x=cos(a)*(15+v*0.8),y=sin(a)*(13+v)
            let r=1.2+1.45*max(0,sin(time*3.2+v*2))
            poly([CGPoint(x:x-r,y:y),CGPoint(x:x-0.35,y:y+0.45),
                  CGPoint(x:x,y:y+r),CGPoint(x:x+0.38,y:y+0.45),
                  CGPoint(x:x+r,y:y),CGPoint(x:x+0.38,y:y-0.43),
                  CGPoint(x:x,y:y-r),CGPoint(x:x-0.35,y:y-0.43)],pale)
        }
    }

    private func drawLettering(_ path: CGPath, color: NSColor, width: CGFloat) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.setStrokeColor(color.cgColor)
        g.setLineWidth(width)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        g.addPath(path)
        g.strokePath()
        g.restoreGState()
    }

    private func miniatureBurger(bite: Bool=false) {
        let bun=NSColor(srgbRed:0.96,green:0.64,blue:0.29,alpha:1)
        let patty=NSColor(srgbRed:0.30,green:0.14,blue:0.10,alpha:1)
        let lettuce=NSColor(srgbRed:0.35,green:0.79,blue:0.29,alpha:1)
        let r:CGFloat=bite ? 4.3 : 6.4
        box(-6.9,-1,r+6.9,3,1.45,ink)
        box(-6.1,0,r+5.4,1.95,0.9,bun)
        box(-7,2,r+7,2.6,0.7,patty)
        line([CGPoint(x:-6.6,y:4),CGPoint(x:-3.1,y:3.8),CGPoint(x:0,y:4.5),
              CGPoint(x:r-0.4,y:4)],lettuce,1.45)
        let dome=NSBezierPath()
        dome.move(to:CGPoint(x:-6.4,y:5))
        dome.curve(to:CGPoint(x:r,y:5),controlPoint1:CGPoint(x:-6.3,y:12),controlPoint2:CGPoint(x:r,y:12))
        dome.close();bun.setFill();dome.fill()
        for j in 0..<(bite ? 2 : 3) { oval(-3.1+CGFloat(j)*2.65,6.4+CGFloat(j%2)*1.13,1.15,0.62,snow) }
    }

    private func patrickSidewalk(_ home: CGFloat,width: CGFloat) -> CGFloat {
        home+min(35,max(9,(width-108)*0.036))
    }

    private func paintPatrick(base: CGFloat,scale: CGFloat) {
        let home=sceneBuildingCenters[0]
        let shop=sceneBuildingCenters[3]
        let sidewalk=patrickSidewalk(home,width:bounds.width)
        let roof=DockPatrick.hoverFeet(base:base,scale:scale,time:weatherTime)
        let position=patrick.pose(home:home,sidewalk:sidewalk,shop:shop,roof:roof,ground:base+3)
        let hue=Self.hotDogColor
        let rose=hue(0xff83b8), petal=hue(0xffb7ce), cream=hue(0xffeafa)
        let t=weatherTime
        let pulse=0.5+0.5*sin(t*2.2)
        let stride=patrick.phase == .outbound || patrick.phase == .returning
        let bob=stride ? 0.95*abs(sin(position.gait*CGFloat.pi)) : 0.0
        let unit=patrick.onRoad ? scale*0.91 : scale
        pose(position.x,position.y+bob,unit,unit) {
            if let g=NSGraphicsContext.current?.cgContext,
               let glow=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                   colors:[rose.withAlphaComponent(0.49+0.17*pulse).cgColor,
                                           rose.withAlphaComponent(0.17).cgColor,rose.withAlphaComponent(0).cgColor] as CFArray,
                                   locations:[0,0.52,1]) {
                let middle=CGPoint(x:0,y:16)
                g.drawRadialGradient(glow,startCenter:middle,startRadius:4,endCenter:middle,endRadius:29+2*pulse,options:[])
            }
            let spin=cos(patrick.turns*2*CGFloat.pi)
            let face=patrick.phase == .spinning ? (spin<0 ? -1 : 1)*max(0.16,abs(spin)) : position.facing
            let happy=patrick.phase == .eating || patrick.phase == .spinning
            let offer=patrick.phase == .buying
            let lift=patrick.chew
            pose(0,0,face,1,angle:patrick.phase == .spinning ? 8*sin(patrick.turns*2*CGFloat.pi) : 0) {
                let foot=CGFloat(2.75)*sin(position.gait*CGFloat.pi)
                oval(-8.6+foot,-0.6,7.6,5.3,ink);oval(-7.5+foot,0.25,5.6,3.9,rose)
                oval(1-foot,-0.6,7.6,5.3,ink);oval(1.9-foot,0.3,5.7,3.9,rose)
                let outline=NSBezierPath()
                outline.move(to:CGPoint(x:-5.6,y:4))
                outline.curve(to:CGPoint(x:-10.0,y:13.5),controlPoint1:CGPoint(x:-10.7,y:4.8),controlPoint2:CGPoint(x:-11.45,y:10.2))
                outline.curve(to:CGPoint(x:-19.6,y:14.5),controlPoint1:CGPoint(x:-14.6,y:11.4),controlPoint2:CGPoint(x:-21,y:10.9))
                outline.curve(to:CGPoint(x:-8.4,y:22.4),controlPoint1:CGPoint(x:-19.4,y:17),controlPoint2:CGPoint(x:-13.2,y:20.7))
                outline.curve(to:CGPoint(x:1.25,y:40),controlPoint1:CGPoint(x:-5.5,y:28.1),controlPoint2:CGPoint(x:-3.9,y:39.3))
                outline.curve(to:CGPoint(x:7.2,y:23),controlPoint1:CGPoint(x:4.8,y:41.9),controlPoint2:CGPoint(x:5.5,y:33.0))
                outline.curve(to:CGPoint(x:19.6,y:14.5),controlPoint1:CGPoint(x:12.8,y:22.3),controlPoint2:CGPoint(x:21.5,y:17.7))
                outline.curve(to:CGPoint(x:10.5,y:13.7),controlPoint1:CGPoint(x:17.9,y:12.3),controlPoint2:CGPoint(x:13,y:12.8))
                outline.curve(to:CGPoint(x:6.5,y:4.1),controlPoint1:CGPoint(x:12.4,y:9.4),controlPoint2:CGPoint(x:9.8,y:4.5))
                outline.close()
                rose.setFill();outline.fill();ink.setStroke();outline.lineWidth=1.32;outline.stroke()
                if let g=NSGraphicsContext.current?.cgContext,
                   let fill=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                       colors:[petal.cgColor,rose.withAlphaComponent(0).cgColor] as CFArray,locations:[0,1]) {
                    g.saveGState();outline.addClip()
                    let center=CGPoint(x:-4,y:32)
                    g.drawRadialGradient(fill,startCenter:center,startRadius:1,endCenter:center,endRadius:22,options:[])
                    g.restoreGState()
                }
                let shorts=hue(0xbade5e),moss=hue(0x789b43),purple=hue(0x9262b0)
                box(-9,4,18.3,8.4,3.2,moss)
                box(-8.55,5,17.3,7.2,2.9,shorts)
                for cx in [CGFloat(-5.5),4.9] {
                    for k in 0..<4 {
                        let a=CGFloat(k)*1.57
                        oval(cx+cos(a)*1.04-0.96,8+sin(a)*1.04-0.83,1.92,1.66,purple)
                    }
                }
                oval(-0.65,13.1,1.45,0.94,hue(0xc75e8d))
                for x in [CGFloat(-3.6),2.5] {
                    oval(x-1.75,23.8,4.55,6.8,ink);oval(x-1.32,24.1,3.75,6.1,cream)
                    if happy && lift>0.36 {
                        line([CGPoint(x:x-0.8,y:25.5),CGPoint(x:x+0.43,y:27.0),CGPoint(x:x+1.6,y:25.7)],ink,0.86)
                    } else {
                        oval(x+0.35,25.0,1.44,2.42,ink)
                    }
                }
                if happy {
                    let mouth=NSBezierPath()
                    mouth.move(to:CGPoint(x:-6.3,y:22.75))
                    mouth.curve(to:CGPoint(x:7.2,y:22.9),controlPoint1:CGPoint(x:-2,y:21),controlPoint2:CGPoint(x:3.8,y:21))
                    mouth.curve(to:CGPoint(x:-6.3,y:22.75),controlPoint1:CGPoint(x:5.7,y:14.4-1.4*lift),controlPoint2:CGPoint(x:-4.95,y:15))
                    mouth.close();hue(0x733051).setFill();mouth.fill()
                    oval(-2.3,17.2-lift*0.56,5.5,2.05,hue(0xf27598))
                    box(-2.8,21.0,6,1.38,0.55,cream)
                    oval(-9.2,20.1,4,1.9,hue(0xff698e));oval(6.5,20.1,3.7,1.9,hue(0xff698e))
                } else {
                    line([CGPoint(x:-3.2,y:21.3),CGPoint(x:0.1,y:19),CGPoint(x:5.1,y:21.4)],hue(0xa14664),0.98)
                }
                if patrick.hasBurger {
                    let bite=patrick.phase == .eating ? patrick.bites : 0
                    let biteScale=1-CGFloat(bite)*0.115
                    let bx=12.0-5.0*lift,by=9.15+8.55*lift
                    line([CGPoint(x:10,y:15),CGPoint(x:14.4,y:12.9),CGPoint(x:bx,y:by+1.15)],ink,3.3)
                    line([CGPoint(x:10,y:15),CGPoint(x:14.4,y:12.9),CGPoint(x:bx,y:by+1.15)],petal,2.3)
                    pose(bx,by,biteScale,biteScale) { miniatureBurger(bite:bite>0) }
                } else if offer {
                    // Hold up a coin at the always-open counter before receiving the burger.
                    let cy=12+3*sin(patrick.age*1.05)
                    line([CGPoint(x:10,y:15),CGPoint(x:14.7,y:14),CGPoint(x:19,y:cy)],petal,2.8)
                    oval(17.2,cy-1.7,4.0,4.0,hue(0xd58b33));oval(17.6,cy-1.2,3.0,3.0,gold)
                }
            }
            if happy {
                for i in 0..<3 {
                    let k=CGFloat(i)
                    let q=(patrick.age*0.39+k*0.32).truncatingRemainder(dividingBy:1)
                    let x=(-1+CGFloat(i))*13.0+2.3*sin(q*3.2+k)
                    let y=34.0+15.0*q
                    let color=petal.withAlphaComponent(0.72*sin(.pi*q))
                    oval(x-3,y,3.6,3.6,color);oval(x-0.3,y,3.6,3.6,color)
                    poly([CGPoint(x:x-2.9,y:y+1.53),CGPoint(x:x+3.3,y:y+1.59),CGPoint(x:x+0.12,y:y-2.5)],color)
                }
            }
        }
    }

    static func snailOffset(at time: CGFloat) -> CGFloat { 56+22*sin(time*0.225) }
    static func snailPositionX(pineapple: CGFloat, shop: CGFloat, scale: CGFloat, time: CGFloat) -> CGFloat {
        pineapple+snailOffset(at:time)*min(scale,max(0.1,(shop-pineapple)/106))
    }
    private func paintGary(base: CGFloat,scale: CGFloat) {
        let c=Self.hotDogColor
        let t=weatherTime
        let x=Self.snailPositionX(pineapple:sceneBuildingCenters[2],shop:sceneBuildingCenters[3],scale:scale,time:t)
        let motion=cos(t*0.225)
        let sign:CGFloat=motion>=0 ? 1 : -1
        let turn=0.27+0.73*min(1,abs(motion)*5)
        let stretch=0.95+0.05*sin(t*2.1)*min(1,abs(motion)*4)
        let y=base+1.2+min(7,model.surface(at:x/max(1,bounds.width))*0.67)
        pose(x,y,sign*scale*stretch*turn,scale) {
            oval(-12,-1,29,4,ink.withAlphaComponent(0.24))
            oval(-13,1,27,8.6,ink);oval(-11.8,1.8,25.6,7.1,c(0x86cdce))
            line([CGPoint(x:0,y:4.5),CGPoint(x:9,y:5.4),CGPoint(x:12,y:9.8)],c(0xa3e8dc),3.2)
            oval(-10.95,3.2,18.6,18.4,ink);oval(-9.92,4.23,16.55,16.3,c(0xf29db3))
            oval(-9.07,14.14,10.05,5.25,c(0xffc6d2))
            let spiral=NSBezierPath()
            for i in 0...24 {
                let angle=CGFloat(i)*0.31
                let r=6.5*(1-CGFloat(i)/27)
                let p=CGPoint(x:-1.5+r*cos(angle),y:12.1+r*sin(angle)*0.85)
                if i==0 { spiral.move(to:p) } else { spiral.line(to:p) }
            }
            c(0xac4168).setStroke();spiral.lineWidth=1.3;spiral.stroke()
            for i in 0...1 {
                let j=CGFloat(i)
                let dx=8+j*5.0, dy=14.7+sin(t*2.8+j)*1.2
                line([CGPoint(x:9+j*1.3,y:6.8),CGPoint(x:dx,y:dy)],ink,2.8)
                line([CGPoint(x:9+j*1.3,y:6.8),CGPoint(x:dx,y:dy)],c(0x84cbbe),1.61)
                oval(dx-2.9,dy-1.5,5.9,5.9,ink);oval(dx-2.3,dy-1,4.7,4.85,c(0xd5e88a))
                oval(dx-0.2,dy-0.04,2.05,2.78,c(0xa94459))
                oval(dx+0.02,dy+1.53,0.83,0.85,snow)
            }
        }
    }

    struct SchoolBubble {
        let x: CGFloat, y: CGFloat, radius: CGFloat, alpha: CGFloat
    }
    static func schoolBubbleTrail(at time: CGFloat) -> [SchoolBubble] {
        (0..<5).map { i in
            let j=CGFloat(i)
            let t=(time/3.1+j*0.2).truncatingRemainder(dividingBy:1)
            return SchoolBubble(x:24+18*t+3.2*sin(t*5+j)*t,
                                y:49+31*t,radius:1.7+3.55*t,
                                alpha:min(0.95,1.7*(1-t)))
        }
    }
    private func schoolBubbles(at time: CGFloat) {
        let c=Self.hotDogColor
        for b in Self.schoolBubbleTrail(at:time) {
            let ring=NSBezierPath(ovalIn:CGRect(x:b.x-b.radius,y:b.y-b.radius,width:b.radius*2,height:b.radius*2))
            c(0x75cdf4).withAlphaComponent(0.21*b.alpha).setFill();ring.fill()
            c(0xaeecff).withAlphaComponent(b.alpha).setStroke();ring.lineWidth=0.91;ring.stroke()
            oval(b.x-b.radius*0.61,b.y+b.radius*0.20,1.34,0.76,snow.withAlphaComponent(b.alpha))
        }
    }

    private func postalEnvelope() {
        box(-5.2,-2.9,10.4,6.4,1.1,ink)
        box(-4.5,-2.2,9,5.0,0.6,snow)
        let fold=NSColor(srgbRed:0.48,green:0.62,blue:0.76,alpha:1)
        line([CGPoint(x:-4.3,y:2.2),CGPoint(x:0,y:-0.4),CGPoint(x:4.2,y:2.2)],fold,0.64)
        oval(2.5,0.45,1.2,1.2,red)
    }

    private func mailbox(opening: CGFloat) {
        let post=NSColor(srgbRed:0.22,green:0.47,blue:0.56,alpha:1)
        let blue=NSColor(srgbRed:0.17,green:0.56,blue:0.75,alpha:1)
        oval(-12,-0.65,24,4,frost)
        box(-3,1,6.0,16,1.2,ink)
        box(-1.7,2,3.1,13,0.9,post)
        box(-11,13,24,17,4.8,ink)
        box(-10,14,22,15,4.2,blue)
        oval(-9.2,26.4,19.3,4.8,frost)
        oval(-8.1,27.6,16.0,3.2,snow)
        box(-10.5,18.1,15.8,7.6,1.75,ink)
        box(-10.1,18.3,14.8,7.15,1.55,post)
        box(-9.8,18.35,14.25,7.05*(1-opening),1.4,blue)
        if opening<0.62 { box(-7.5,21.3,8.5,1.5,0.6,ink.withAlphaComponent(1-opening)) }
        if opening>0.03 { box(-11-opening*2.6,17.6,15.6+opening*2.6,1.6,0.7,post) }
        box(5.2,16,1.25,11.7,0.55,ink)
        box(5.4,25.4,7.0,4.5,0.75,red)
    }

    private func districtHome(style: Int, opening: CGFloat) {
        let c=Self.hotDogColor
        let tones:[UInt32]=[0x5fa3b7,0x967bba,0x75aca0,0xb87578,0x93a778,0x6788b6]
        let trims:[UInt32]=[0x46728c,0x705d91,0x4a7b79,0x915563,0x6c835d,0x4f658f]
        let wall=c(tones[style]), trim=c(trims[style])
        let width: CGFloat=[21,18,24,21,23,19][style]
        let high: CGFloat=[24,29,25,26,23,28][style]
        let crown: CGFloat=[-1,1.7,0,1.3,-1.4,1][style]
        let pipeSide: CGFloat=style%2==0 ? 1 : -1
        let x=width/2
        let glass=c(0xffd18c)
        let gleam=c(0xbce1e2)
        oval(-x-3,-1.4,width+6,5.3,ink.withAlphaComponent(0.26))
        // Small bent exhaust pipe, not an ordinary chimney/roof silhouette.
        let pipe=NSBezierPath()
        pipe.move(to:CGPoint(x:pipeSide*5.7,y:high-4.5))
        pipe.curve(to:CGPoint(x:pipeSide*(x+3.1),y:high+4.4),
                   controlPoint1:CGPoint(x:pipeSide*5.7,y:high+3.8),
                   controlPoint2:CGPoint(x:pipeSide*(x+0.2),y:high+3.4))
        pipe.lineWidth=4.5;pipe.lineCapStyle = .round;ink.setStroke();pipe.stroke()
        pipe.lineWidth=2.62;gleam.setStroke();pipe.stroke()
        oval(pipeSide*(x+3.1)-1.9,high+2.9,3.8,2.9,trim)
        let hull=NSBezierPath()
        hull.move(to:CGPoint(x:-x,y:2))
        hull.curve(to:CGPoint(x:crown-x*0.77,y:high-3.1),
                   controlPoint1:CGPoint(x:-x-0.15,y:high*0.32),
                   controlPoint2:CGPoint(x:crown-x*0.95,y:high-6.3))
        hull.curve(to:CGPoint(x:crown+x*0.71,y:high-3.1),
                   controlPoint1:CGPoint(x:crown-x*0.48,y:high+2.1),
                   controlPoint2:CGPoint(x:crown+x*0.32,y:high+2.1))
        hull.curve(to:CGPoint(x:x,y:2),controlPoint1:CGPoint(x:crown+x*0.94,y:high*0.78),
                   controlPoint2:CGPoint(x:x+0.48,y:high*0.28))
        hull.close()
        wall.setFill();hull.fill();hull.lineWidth=1.8;ink.setStroke();hull.stroke()
        let bandY=high*0.48
        line([CGPoint(x:-x+1.9,y:bandY-0.8),CGPoint(x:0,y:bandY-1.9),CGPoint(x:x-1.8,y:bandY-0.68)],
             trim,0.83)
        for i in -1...1 {
            let xx=CGFloat(i)*width*0.36
            oval(xx-0.58,bandY-1.59,1.16,1.16,gleam.withAlphaComponent(0.79))
        }
        line([CGPoint(x:crown-x*0.73,y:high-3.2),CGPoint(x:crown-x*0.37,y:high-0.3),
              CGPoint(x:crown+x*0.27,y:high),CGPoint(x:crown+x*0.64,y:high-2.8)],frost,3.0)
        line([CGPoint(x:crown-x*0.57,y:high-1.3),CGPoint(x:crown-x*0.15,y:high+0.15),
              CGPoint(x:crown+x*0.32,y:high-0.25)],snow,1.65)
        func port(_ cx: CGFloat,_ cy: CGFloat,_ size: CGFloat) {
            let r=size/2
            oval(cx-r-1,cy-r-1,size+2,size+2,ink)
            oval(cx-r-0.2,cy-r-0.2,size+0.4,size+0.4,gleam)
            oval(cx-r+0.69,cy-r+0.69,size-1.38,size-1.38,glass)
            oval(cx-0.88,cy+0.47,1.4,0.85,snow)
        }
        if style==0 || style==3 || style==5 { port(-2.8,high-7.8,5.1);port(4.1,high-8.8,3.7) }
        else { port(crown,high-8.8,6.0) }
        box(-5.1,2.55,10.2,14.6,3.35,ink)
        if opening>0.001 {
            let shine=c(0xffc675)
            oval(-6.7,-2.3,13.4,6.1,shine.withAlphaComponent(0.51*opening))
            box(-4.35,3.0,8.7,12.9,2.65,shine.withAlphaComponent(0.69+0.30*opening))
        }
        let panel=8.9*(1-0.88*opening)
        let hinge:CGFloat = -4.43
        poly([CGPoint(x:hinge,y:3.05),CGPoint(x:hinge+panel,y:3.1+opening*2.4),
              CGPoint(x:hinge+panel,y:15.05-opening*2.3),CGPoint(x:hinge,y:15.45)],trim)
        if opening<0.40 {
            oval(-1.88,10.0,3.4,3.05,ink)
            oval(-1.22,10.53,2.03,1.93,gleam)
        }
        oval(hinge+panel-0.95,7.0,1.06,1.14,glass)
        box(-5.7,0.65,11.4,1.84,0.86,frost)
    }

    private func commerceFigures(_ layout: DockCommerce.Layout, base: CGFloat) {
        guard layout.width>=240,let g=NSGraphicsContext.current?.cgContext else { return }
        let scale=0.79*layout.unit
        if let p=commerce.poster {
            let travel=p.timing(layout)
            let elapsed=p.t-travel
            let progress=elapsed<0 ? min(1,p.t/travel) : max(0,1-max(0,elapsed-1.82)/travel)
            let x=layout.left+(p.approach(layout)-layout.left)*progress
            let sign: CGFloat = elapsed<=1.82 ? 1 : -1
            let gait=(p.t<=travel || elapsed>1.82) ? (x-layout.left)/(29*layout.unit) : 0.5
            pose(x,base+1.2,sign*scale,scale) {
                residentSprite(p.actor,gait:gait)
                if elapsed<1.13 {
                    let insert=min(1,max(0,(elapsed-0.36)/0.77))
                    g.saveGState();g.setAlpha(1-max(0,(insert-0.70)/0.30))
                    pose(10+insert*5,10+insert*12,0.86,0.86,angle:insert*16) { postalEnvelope() }
                    g.restoreGState()
                }
            }
        }
        for customer in commerce.customers.sorted(by:{ $0.depth>$1.depth }) {
            let direction=customer.facing
            let exiting=customer.phase == .eating
            let y=base+customer.depth*layout.unit
            let age=customer.age
            var visibility:CGFloat=1
            if customer.phase == .departing { visibility=min(1,max(0,(age-0.12)/0.39)) }
            if customer.phase == .entering { visibility=max(0,1-max(0,age-0.14)/0.42) }
            g.saveGState();g.setAlpha(visibility)
            pose(customer.x,y,direction*scale,scale) {
                residentSprite(customer.actor,gait:customer.steps)
                if exiting {
                    let nibbles=max(0,sin(age*3.8))
                    let handY=customer.actor == .gary ? 6+2*nibbles : 10+8*nibbles
                    pose(12-nibbles*2,handY,0.85,0.85,angle:-14+20*nibbles) {
                        miniatureBurger(bite:age>1.2 && nibbles>0.25)
                    }
                    if nibbles>0.89 {
                        oval(15,handY+4.6,1.5,1.3,gold)
                        oval(17,handY+2.4,1.0,1.1,gold)
                    }
                }
            }
            g.restoreGState()
        }
    }

    private func drawPlowBall(_ ball:PlowSnowball, blade:CGFloat) {
        guard ball.radius>=0.7,let image=PlowSnowball.image else { return }
        let r=ball.radius
        let g=NSGraphicsContext.current!.cgContext
        pose(blade+r,r*0.92,angle:ball.spin*180 / .pi) {
            g.draw(image,in:CGRect(x:-r,y:-r,width:2*r,height:2*r))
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
            let pawOrigins: [CGFloat] = [-8.0,-4.0,3.0,6.0]
            for (index,x) in pawOrigins.enumerated() {
                let gait = Double(p) + Double(index % 2) * Double.pi
                let stride = CGFloat(Darwin.sin(gait) * 5.5)
                let toes = Double(p) + Double(index) * 1.7
                let peak = CGFloat(max(0.0,Darwin.cos(toes)) * 4.0)
                line([CGPoint(x:x,y:5),CGPoint(x:x+stride,y:0.7+peak)],body,2.1)
                oval(x+stride-1,0.6+peak,2.8,1.65,snow)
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

    private func deliveryGift(_ style:Int) {
        let paper:[NSColor]=[red,
            NSColor(srgbRed:0.18,green:0.63,blue:0.38,alpha:1),
            NSColor(srgbRed:0.26,green:0.50,blue:0.91,alpha:1),
            NSColor(srgbRed:0.59,green:0.37,blue:0.79,alpha:1),gold]
        let color=paper[style], ribbon=style==0 || style==2 ? gold : snow
        let w:[CGFloat]=[12,9,13,11,15], h:[CGFloat]=[9,13,7,10,6]
        let width=w[style],height=h[style]
        box(-width/2-0.65,0,width+1.3,height+0.8,1.5,ink.withAlphaComponent(0.68))
        box(-width/2,0.65,width,height,style==3 ? 3 : 1.15,color)
        box(-width/2-0.6,height-1,width+1.2,2.1,0.65,color.highlight(withLevel:0.22) ?? color)
        box(-1.0,0.7,2.0,height+0.35,0.4,ribbon)
        if style==0 || style==3 { box(-width/2,height*0.45,width,1.1,0.3,ribbon) }
        if style==4 {
            for j in [-1,1] { oval(CGFloat(j)*width*0.27-0.75,1.9,1.5,1.5,snow) }
        }
        line([CGPoint(x:0,y:height+0.5),CGPoint(x:-3,y:height+3.0),CGPoint(x:-3.7,y:height+1.6),
              CGPoint(x:0,y:height+0.5),CGPoint(x:3.7,y:height+1.6),CGPoint(x:3,y:height+3.0),
              CGPoint(x:0,y:height+0.5)],ribbon,1.25)
    }

    private func giftStride(_ walk:DockGiftCollector.Walk,at time:CGFloat) -> ResidentStride {
        ResidentStride(abs(walk.fraction(at:time)-walk.from)*bounds.width/ResidentStride.stepDistance)
    }

    private func giftStackAnchor(_ walk:DockGiftCollector.Walk,at time:CGFloat) -> CGPoint {
        let x=walk.fraction(at:time)*bounds.width
        let stride=giftStride(walk,at:time)
        let k=giftCollectorScale
        return CGPoint(x:x+CGFloat(walk.side)*(stride.torsoShift-15)*k,
                       y:giftGround(x)+(stride.torsoLift+14.0)*k)
    }

    private func giftLaunch(_ walk:DockGiftCollector.Walk,at time:CGFloat) -> CGPoint {
        let x=walk.fraction(at:time)*bounds.width
        let stride=giftStride(walk,at:time),k=giftCollectorScale
        return CGPoint(x:x+CGFloat(walk.side)*(stride.torsoShift+14.4+stride.handX(1))*k,
                       y:giftGround(x)+(stride.torsoLift+28.2+stride.handY(1))*k)
    }

    // Draw the carried stack at the rear claw in both scene windows. No stationary tower.
    func paintGiftTower(from bottom:CGFloat,through top:CGFloat) {
        guard let walk=giftCollector.walk else {return}
        let anchor=giftStackAnchor(walk,at:weatherTime)
        let step=DockGiftCollector.layerHeight
        if let held=giftCollector.held {
            if anchor.y>=bottom-16 && anchor.y<=top {
                pose(anchor.x,anchor.y,1.04,0.89,angle:-4) {deliveryGift(held.style)}
            }
            for (i,style) in giftCollector.layers.enumerated() {
                let index=CGFloat(i+1),y=anchor.y+index*step
                guard y>=bottom-16 && y<=top else {continue}
                let x=anchor.x+2.1*sin(index*0.92)
                pose(x,y,1.04,0.89,angle:2.8*sin(index*1.47)) {deliveryGift(Int(style))}
            }
        }
        guard let toss=giftCollector.toss else {return}
        let launch=giftLaunch(walk,at:min(weatherTime,toss.release))
        let x:CGFloat,y:CGFloat,angle:CGFloat
        if weatherTime<toss.release {
            let progress=min(1,max(0,(weatherTime-toss.born)/(toss.release-toss.born)))
            let eased=progress*progress*(3-2*progress)
            let x0=toss.drop.fraction*bounds.width
            x=x0+(launch.x-x0)*eased
            let y0=giftGround(x0)
            y=y0+(launch.y-y0)*eased
            angle=toss.drop.tilt*(1-eased)
        } else {
            let p=min(1,max(0,(weatherTime-toss.release)/(toss.ends-toss.release)))
            // Chase the *current* position of the walking claw, not its old screen location.
            let index=toss.pickupOnly ? 0 : CGFloat(giftCollector.layers.count+1)
            x=launch.x+(anchor.x+2.1*sin(index*0.92)-launch.x)*p
            y=launch.y+(anchor.y+index*step-launch.y)*p+(toss.pickupOnly ? 4 : 43)*sin(p*CGFloat.pi)
            angle=(toss.pickupOnly ? 12 : 38)*sin(p*CGFloat.pi*2)
        }
        guard y>=bottom-16 && y<=top else {return}
        pose(x,y,1.04,0.89,angle:angle) {deliveryGift(toss.drop.style)}
    }

    private func paintGiftCollector() {
        guard let walk=giftCollector.walk else {return}
        let x=walk.fraction(at:weatherTime)*bounds.width
        let gait=abs(x-walk.from*bounds.width)/ResidentStride.stepDistance
        var reach:CGFloat=0,raise:CGFloat=0,pickX:CGFloat=13
        if let toss=giftCollector.toss,weatherTime<toss.release {
            let p=min(1,max(0,(weatherTime-toss.born)/DockGiftCollector.handTime))
            raise=p*p*(3-2*p);reach=1-raise
            pickX=min(24,max(-12,(toss.drop.fraction*bounds.width-x)*CGFloat(walk.side)/giftCollectorScale))
        } else if let toss=giftCollector.toss,weatherTime<toss.release+0.28 {
            raise=max(0,1-(weatherTime-toss.release)/0.28)
        } else if let next=walk.pickups.first {
            reach=max(0,min(1,1-(next.time-weatherTime)/DockGiftCollector.reachTime))
            pickX=min(24,max(-12,(next.drop.fraction*bounds.width-x)*CGFloat(walk.side)/giftCollectorScale))
        }
        let claws=GiftClaws(carrying:giftCollector.held != nil,reach:reach,raise:raise,pickX:pickX)
        let scale=giftCollectorScale
        pose(x,giftGround(x),CGFloat(walk.side)*scale,scale) {
            residentSprite(.crab,gait:gait,wearScarf:false,giftClaws:claws)
        }
    }

    private func paintPlowGifts(blade:CGFloat) {
        for (i,parcel) in giftCollector.plowCargo.enumerated() {
            let x=blade+4.5+CGFloat(i%3)*6.3
            let y=2.4+CGFloat(i/3)*5.9+0.9*abs(sin(weatherTime*9+CGFloat(i)))
            pose(x,y,0.73,0.73,angle:parcel.tilt+7*sin(weatherTime*5+CGFloat(i))) {
                deliveryGift(parcel.style)
            }
        }
    }

    private func meltingSnow(width: CGFloat, time: CGFloat) {
        let iceBlue=NSColor(srgbRed:0.61,green:0.80,blue:0.93,alpha:1)
        let coolEdge=NSColor(srgbRed:0.27,green:0.57,blue:0.74,alpha:1)
        for thread in cachedMeltThreads {
            let x=thread.x,y=thread.seam,w=thread.width,tip=x+thread.tilt,bottom=y-thread.drop
            // A short taper attached to the underside. Its tip is a wet sheen, not another snow border.
            let p=NSBezierPath()
            p.move(to:CGPoint(x:x-w/2,y:y-0.8))
            p.curve(to:CGPoint(x:tip,y:bottom),controlPoint1:CGPoint(x:x-w*0.31,y:y-2.0),
                    controlPoint2:CGPoint(x:tip-w*0.29,y:bottom+0.4))
            p.curve(to:CGPoint(x:x+w/2,y:y-0.7),controlPoint1:CGPoint(x:tip+w*0.37,y:bottom+0.24),
                    controlPoint2:CGPoint(x:x+w*0.25,y:y-2.2))
            p.close()
            iceBlue.withAlphaComponent(0.71).setFill();p.fill()
            line([CGPoint(x:x-0.19,y:y-1.17),CGPoint(x:tip,y:bottom+0.79)],
                 snow.withAlphaComponent(0.66),0.50)
            if let drop=DockWinterLayout.meltDrop(thread,at:time) {
                let bead=NSBezierPath()
                bead.move(to:CGPoint(x:drop.x,y:drop.y+1.75))
                bead.curve(to:CGPoint(x:drop.x,y:drop.y-1.10),
                           controlPoint1:CGPoint(x:drop.x-2.13,y:drop.y-0.14),
                           controlPoint2:CGPoint(x:drop.x-1.20,y:drop.y-1.12))
                bead.curve(to:CGPoint(x:drop.x,y:drop.y+1.75),
                           controlPoint1:CGPoint(x:drop.x+1.20,y:drop.y-1.12),
                           controlPoint2:CGPoint(x:drop.x+2.13,y:drop.y-0.14))
                bead.close()
                iceBlue.withAlphaComponent(drop.opacity*0.84).setFill();bead.fill()
                bead.lineWidth=0.32;coolEdge.withAlphaComponent(drop.opacity*0.54).setStroke();bead.stroke()
                oval(drop.x-0.46,drop.y-0.24,0.65,0.84,snow.withAlphaComponent(drop.opacity*0.85))
            }
        }
    }

    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        let w=bounds.width
        guard w>200 else { return }
        let left=Self.trafficInset
        let right=w-Self.trafficInset
        let span=right-left
        let base=ground
        let t=model.clock
        guard let g=NSGraphicsContext.current?.cgContext else { return }
        // The scene is a hand-drawn overlay, not part of a player's window.
        // Clip buildings, residents and snow alike at the real window border.
        g.saveGState()
        defer { g.restoreGState() }
        if let snowClip {
            guard !snowClip.isEmpty else { return }
            g.addPath(snowClip)
            g.clip()
        }

        let ledge=CGRect(x:0,y:base,width:w,height:1)
        let continuous=model.banks.map { max(1.15,$0) }
        if w != cachedMeltWidth {
            cachedMeltWidth=w
            cachedMeltHem=DockWinterLayout.meltHem(width:w)
            cachedMeltShine=DockWinterLayout.meltHem(width:w,depthScale:0.88)
            cachedMeltThreads=DockWinterLayout.meltThreads(width:w)
        }
        // Full-width translucent run-off, under the solid snow and below the native Dock icons.
        if let hem=cachedMeltHem,let inner=cachedMeltShine {
            g.setFillColor(CGColor(red:0.58,green:0.76,blue:0.88,alpha:0.45));g.addPath(hem);g.fillPath()
            g.setFillColor(CGColor(red:0.76,green:0.89,blue:0.97,alpha:0.43));g.addPath(inner);g.fillPath()
        }
        g.setFillColor(SnowProfile.shadow)
        g.addPath(DockWinterLayout.snowOutline(continuous,in:ledge,lift:-1.75));g.fillPath()
        g.setFillColor(SnowProfile.frost)
        g.addPath(DockWinterLayout.snowOutline(continuous,in:ledge));g.fillPath()
        g.setStrokeColor(SnowProfile.highlight)
        g.setLineWidth(1.2);g.addPath(DockWinterLayout.snowOutline(continuous,in:ledge,lift:0.1));g.strokePath()
        meltingSnow(width:w,time:weatherTime)

        if w != cachedSceneryWidth {
            cachedSceneryWidth=w
            cachedPeaks=Self.sceneryPeaks(width:w)
            cachedTrees=Self.festiveTrees(width:w)
            cachedSnowmen=Self.festiveSnowmen(width:w)
            cachedReef=Self.scatteringReef(width:w,peaks:cachedPeaks)
        }
        for peak in cachedPeaks {
            pose(peak.x,base+0.65) { snowPeak(peak) }
        }
        for (i,patch) in cachedReef.enumerated() {
            let sway=patch.kind.tall ? DockWeather.buildingAngle(at:weatherTime,x:patch.x/w,index:11+i)*0.4 : 0
            pose(patch.x,base+0.8,patch.mirror ? -patch.scale : patch.scale,patch.scale,angle:sway) {
                reefDetail(patch.kind)
            }
        }
        g.saveGState()
        func landingHeight(_ u: CGFloat) -> CGFloat {
            1.6+model.surface(at:u)*0.85
        }
        windRibbons(width:w,time:weatherTime)
        for leaf in DockWeather.leaves(at:weatherTime,width:w,ground:base,snowHeight:landingHeight) { drawMapleLeaf(leaf) }
        g.restoreGState()
        for leaf in leafLitter.fallen {
            let x=leaf.fraction*w,y=base+landingHeight(leaf.fraction)+1.1
            drawMapleLeaf(.init(position:CGPoint(x:x,y:y),angle:leaf.tilt,
                                scale:leaf.scale,opacity:0.95,tint:leaf.tint),flat:true)
        }

        let buildingScale = min(0.90,max(0.32,span*0.09/67))
        // Trees are in the scenery layer. The resident and vehicle passes remain in front.
        for (i, tree) in cachedTrees.enumerated() {
            let lean=DockWeather.buildingAngle(at:weatherTime,x:tree.x/w,index:i+7)*1.40
            pose(tree.x,base+1,tree.scale,tree.scale,angle:lean) { festiveFir(i) }
        }
        for (i,pair) in zip(Self.buildings,sceneBuildingCenters).enumerated() {
            let (building,x)=pair
            let scale: CGFloat = building == .boatingSchool ? min(0.82,buildingScale) :
                (building == .krab ? Self.shopScale(buildingScale) : buildingScale)
            let lean=DockWeather.buildingAngle(at:weatherTime,x:x/w,index:i)
            pose(x,base,scale,scale,angle:lean) {
                let collectorDoor=building == .krab
                    ? min(1,max(0,(giftCollector.doorUntil-weatherTime)/0.23)) : 0
                seaBuilding(building,opening:max(neighbors.door(i),collectorDoor),wind:DockWeather.gust(at:weatherTime,x:x/w))
                if building == .boatingSchool { schoolBubbles(at:weatherTime) }
                for decor in Self.festiveEaves(building) {
                    let sway=sin(t*1.20+CGFloat(i)*0.97)*0.38
                    pose(decor.x+sway,decor.y,decor.size,decor.size) {
                        switch decor.kind {
                        case .lantern: festiveLantern()
                        case .knot: festiveKnot()
                        }
                    }
                }
            }
            if building == .krab {
                let y=Self.moneyBagCenter(base:base,scale:scale,time:weatherTime)
                pose(x,y,scale,scale) { moneyBag(at:weatherTime) }
            } else if building == .bucket {
                let y=Self.hotDogCenter(base:base,scale:scale,width:w,time:weatherTime)
                pose(x,y,scale,scale) { floatingHotDog(at:weatherTime) }
            } else if building == .pineapple {
                let y=Self.jugglerCenter(base:base,scale:scale,time:weatherTime)
                pose(x,y,scale,scale) { jugglingSponge(at:weatherTime) }
            } else if building == .moai {
                let y=Self.squidRoofCenter(base:base,scale:scale,time:weatherTime)
                pose(x+Self.squidRoofShift*scale,y,scale,scale) { squidBlowingBubbles(at:weatherTime) }
            }
        }
        let schoolX=sceneBuildingCenters[6]
        let schoolScale=min(0.82,buildingScale)
        let burgerY=Self.hotDogCenter(base:base,scale:schoolScale,width:w,time:weatherTime+0.7)
        pose(schoolX,burgerY,schoolScale,schoolScale) { floatingHotDog(at:weatherTime+0.7,burger:true) }
        paintPatrick(base:base,scale:buildingScale)
        if !commerce.actors.contains(.gary) { paintGary(base:base,scale:buildingScale) }
        let business=commerceLayout
        let homeScale=business.unit*0.75
        for home in business.homes {
            pose(home.x,base+DockCommerce.doorstepDepth*business.unit-2.75*homeScale,homeScale,homeScale) {
                districtHome(style:home.style,opening:commerce.door(home.id))
            }
        }
        if business.width>=240 {
            pose(business.mailbox,base+1,business.unit,business.unit) {
                mailbox(opening:commerce.poster?.hatch(business) ?? 0)
            }
        }
        // Static decorations stay in the same scenery plane as the trees.
        // Keep the two original edge snowmen as decorations, away from these placements.
        for (i,decor) in cachedSnowmen.enumerated() {
            let lean=DockWeather.snowmanAngle(at:weatherTime,x:decor.x/w,index:i)
            pose(decor.x,base+decor.setback,angle:lean) { snowman(decor.scale,trim:i%2==1) }
        }
        for i in 0...1 {
            let x=i==0 ? 15 : w-15
            let lean=DockWeather.snowmanAngle(at:weatherTime,x:x/w,index:8+i)
            pose(x,base-SnowProfile.lowerAtCorner(x,width:w,radius:DockWinterLayout.corner),angle:lean) { snowman(0.70) }
        }

        let delivery=santaDelivery
        for gift in delivery.gifts(at:weatherTime,snowHeight:landingHeight) {
            if gift.landed {
                oval(gift.x-6,gift.y-0.8,12,2.8,ink.withAlphaComponent(gift.opacity*0.30))
            }
            g.saveGState();g.setAlpha(gift.opacity)
            pose(gift.x,gift.y,angle:gift.angle) { deliveryGift(gift.style) }
            g.restoreGState()
        }
        for parcel in visibleGroundGifts
            where parcel.id != giftCollector.toss?.drop.id && parcel.id != giftCollector.held?.id {
            let x=parcel.fraction*w
            let y=giftGround(x)
            oval(x-6,y-0.8,12,2.8,ink.withAlphaComponent(0.30))
            pose(x,y,angle:parcel.tilt) { deliveryGift(parcel.style) }
        }

        paintSandy(base:base,snowHeight:landingHeight)

        for trip in neighbors.trips.sorted(by:{ $0.lane<$1.lane }) {
            let p=trip.pose(at:neighbors.now)
            let scale=min(0.85,max(0.55,buildingScale))
            let y=base-p.depth*0.53+1
            g.saveGState();g.setAlpha(p.opacity)
            pose(p.x,y,p.facing*scale,scale) { residentSprite(trip.resident, gait:p.gait) }
            g.restoreGState()
            if let host=trip.host {
                let delta=neighbors.now-trip.start-trip.threshold
                if delta > -0.65, delta < DockNeighborhood.Trip.doorTime {
                    let fade=min(1,(delta+0.65)/0.25,max(0,1-delta/DockNeighborhood.Trip.doorTime))
                    g.saveGState();g.setAlpha(fade)
                    pose(trip.destinationX+9*(1-max(0,delta)/DockNeighborhood.Trip.doorTime),base,-scale,scale) {
                        residentSprite(host,gait:delta*ResidentStride.stepRate)
                    }
                    g.restoreGState()
                }
            }
        }

        commerceFigures(business,base:base)
        // Pedestrians stay indoors for the whole convoy, or the ordinary sleigh loop.
        if let progress=model.sleighProgress {
            let heading=sin(progress*2*CGFloat.pi)
            let forward=model.sleighLeads ? model.leftToRight : heading>=0
            let wave:CGFloat = model.sleighLeads ? (forward ? progress : 1-progress)
                : (progress<=0.5 ? progress*2 : (1-progress)*2)
            let scale:CGFloat=model.sleighLeads ? 1 : 0.22+0.78*min(1,abs(heading)*7)
            let opacity=min(1,min(progress*15,(1-progress)*15))
            let clearance=DockWinterModel.clearance
            let center=left+clearance*0.5+(span-clearance)*wave
            g.saveGState();g.setAlpha(opacity)
            pose(center+(forward ? -52:52)*scale,base+2,(forward ? 0.86 : -0.86)*scale,0.86) { santa() }
            g.restoreGState()
        }
        if model.truckInLane {
            let direction:CGFloat=model.leftToRight ? 1 : -1
            let x=left+model.truck*span
            let load=min(1,model.ball.radius/18.5)
            pose(x,base+1,direction,1) {
                plow()
                drawPlowBall(model.ball,blade:22)
                paintPlowGifts(blade:22)
                for (i,leaf) in leafLitter.cargo.suffix(5).enumerated() {
                    let j=CGFloat(i)
                    let bounce=abs(sin(t*10.5+j*2.1))*2.5
                    drawMapleLeaf(.init(position:CGPoint(x:19+j*3.3+sin(t*7.2+j)*1.7,y:3+j*0.60+bounce),
                                        angle:leaf.tilt+18*sin(t*6+j),scale:leaf.scale*0.79,opacity:0.97,tint:leaf.tint),flat:true)
                }
                for i in 0..<9 {
                    let f=(t*2.9+CGFloat(i)*0.163).truncatingRemainder(dividingBy:1)
                    let dx=18+f*(12+load*14)
                    let y=4+sin(f*CGFloat.pi)*(7+CGFloat(i%3)*2)
                    oval(dx,y,2+CGFloat(i%3)*0.7,2,snow.withAlphaComponent(0.85*(1-f*0.7)))
                }
            }
        }

        if let relayPaint,let truck=FrostScene.truckImage {
            let y=DockWinterLayout.seamHeight(at:relayPaint.x,width:w)+1.6
            pose(relayPaint.x,y,relayPaint.direction,1) {
                g.draw(truck,in:CGRect(x:-16.5,y:-1,width:33,height:20))
                drawPlowBall(relayPaint.ball,blade:13)
                paintPlowGifts(blade:13)
                for i in 0..<6 {
                    let f=(t*3.3+CGFloat(i)/6).truncatingRemainder(dividingBy:1)
                    oval(15+15*f,1+sin(f * .pi)*8,3-f,2,snow.withAlphaComponent(0.9-f*0.65))
                }
            }
        }
        // Keep the walking crab and his parcels legible in front of the road traffic.
        paintGiftTower(from:0,through:bounds.height)
        paintGiftCollector()
        if let flight=delivery.sleigh(at:weatherTime) {
            let scale=DockSantaDelivery.spriteScale
            pose(flight.x,flight.y,flight.direction*scale,scale) { santa() }
        }
        g.saveGState()
        for (i,f) in falling.enumerated() where !omitAirborneGrainsInFixture {
            let drift=DockWeather.snowDrift(at:weatherTime,x:f.x/w,radius:f.radius)
            if i%2==0,abs(drift)>100 {
                let l=drift*0.045
                line([CGPoint(x:f.x-l,y:f.y+2.5),CGPoint(x:f.x+0.5,y:f.y+0.5)],
                     snow.withAlphaComponent(min(0.65,abs(drift)/325)),max(0.47,f.radius*0.57))
            }
            oval(powderInset+f.x,f.y,f.radius*1.3,f.radius*1.3,snow.withAlphaComponent(0.77))
        }
        g.restoreGState()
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
