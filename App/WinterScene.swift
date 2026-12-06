import AppKit
import QuartzCore

struct IceLedge: Equatable {
    let id: UInt32
    let rect: CGRect
    let radius: CGFloat
    let roundLeft: Bool
    let roundRight: Bool
    let visibleTop: [ClosedRange<CGFloat>]
    let visibleSnow: [CGRect]
    let figureBlockers: [CGRect]
    let hostsFigures: Bool
    let fillsScreen: Bool

    var mainSpan: ClosedRange<CGFloat>? { visibleTop.max { $0.upperBound-$0.lowerBound < $1.upperBound-$1.lowerBound } }
    var hasClearRoad: Bool { visibleTop.count==1 && mainSpan == rect.minX...rect.maxX }
    func edge(at x: CGFloat) -> CGFloat {
        let v=x-rect.minX
        let rounded=(roundLeft && v<radius) || (roundRight && v>rect.width-radius)
        return rect.minY-(rounded ? SnowProfile.lowerAtCorner(v,width:rect.width,radius:radius) : 0)
    }
    func contour(_ depths: [CGFloat], lift: CGFloat=0, rimOnly: Bool=false) -> CGPath {
        SnowProfile.wrapped(depths,at:rect,radius:radius,overlap:7,lift:lift,
                            roundLeft:roundLeft,roundRight:roundRight,rimOnly:rimOnly)
    }
    func exposed(_ x: CGFloat, _ y: CGFloat) -> Bool {
        visibleSnow.contains { x >= $0.minX && x <= $0.maxX && y >= $0.minY && y <= $0.maxY }
    }
}

enum WindowLedges {
    static let refreshInterval = 0.095
    struct Window {
        let id: UInt32
        let rect: CGRect
    }

    /// The Mac NetEase app publishes a transparent outer shell and a floating
    /// control strip as regular CG windows. Only the actual content window
    /// should be decorated. Characterize the shell by geometry and its owner,
    /// not by a localized title or by inspecting the window contents.
    static func musicAuxiliaryIDs(_ ordered: [Window]) -> Set<UInt32> {
        var ignored=Set<UInt32>()
        for (index,window) in ordered.enumerated() {
            let r=window.rect
            if r.height<=72,r.width>=r.height*4.2 {
                ignored.insert(window.id)
                continue
            }
            let area=r.width*r.height
            guard area>0 else { continue }
            for other in ordered.dropFirst(index+1) {
                let child=other.rect
                guard child.width>=360,child.height>=270 else { continue }
                let childArea=child.width*child.height
                if area>=childArea*1.21, area<=childArea*2.9,
                   r.insetBy(dx:22,dy:22).contains(child) {
                    ignored.insert(window.id)
                    break
                }
            }
        }
        return ignored
    }

    static func screenWindows(in frame: CGRect, testWindow: UInt32? = nil) -> [Window] {
        guard let primary=NSScreen.screens.first else { return [] }
        let records=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        let own=Int(ProcessInfo.processInfo.processIdentifier)
        let normal=Int(CGWindowLevelForKey(.normalWindow))
        let accepted=Set([normal,Int(CGWindowLevelForKey(.floatingWindow)),
                          Int(CGWindowLevelForKey(.modalPanelWindow)),Int(CGWindowLevelForKey(.utilityWindow))])
        var acceptedWindows:[Window]=[]
        var knownMusicPIDs:[Int32:Bool]=[:]
        var musicByPID:[Int32:[Window]]=[:]
        for w in records {
            guard let level=w[kCGWindowLayer as String] as? Int,accepted.contains(level),
                  let id=(w[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let pid=(w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  (Int(pid) != own || level==normal || id==testWindow),
                  (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.04,
                  let box=w[kCGWindowBounds as String] as? [String:Any],
                  let q=CGRect(dictionaryRepresentation:box as CFDictionary)
            else { continue }
            let rect=CGRect(x:q.minX-frame.minX,y:primary.frame.maxY-q.maxY-frame.minY,width:q.width,height:q.height)
            let window=Window(id:id,rect:rect)
            acceptedWindows.append(window)
            if (w[kCGWindowOwnerName as String] as? String)?.localizedCaseInsensitiveContains("neteasemusic")==true {
                let isMusic=knownMusicPIDs[pid] ??
                    (NSRunningApplication(processIdentifier:pid)?.bundleIdentifier=="com.netease.163music")
                knownMusicPIDs[pid]=isMusic
                if isMusic { musicByPID[pid,default:[]].append(window) }
            }
        }
        var ignored=Set<UInt32>()
        for family in musicByPID.values { ignored.formUnion(musicAuxiliaryIDs(family)) }
        return acceptedWindows.filter { !ignored.contains($0.id) }

    }

    static func visible(in frame: CGRect, testWindow: UInt32?) -> [IceLedge] {
        project(screenWindows(in:frame,testWindow:testWindow),size:frame.size,testWindow:testWindow)
    }

    // These are AppKit desktop coordinates, not window pixels.
    static func airborneMask(size: CGSize, origin: CGPoint, appWindows: [CGRect]) -> CGPath? {
        let bounds=CGRect(origin:.zero,size:size)
        var remaining=[bounds]
        for window in appWindows {
            let local=window.offsetBy(dx:-origin.x,dy:-origin.y).insetBy(dx:-1,dy:-1)
            if local.intersects(bounds) {
                remaining=remaining.flatMap { clip($0,excluding:local) }
                if remaining.isEmpty { break }
            }
        }
        guard remaining != [bounds] else { return nil }
        let path=CGMutablePath()
        for rect in remaining { path.addRect(rect) }
        return path
    }

    private static func clip(_ a: CGRect, excluding b: CGRect) -> [CGRect] {
        let cut=a.intersection(b)
        guard !cut.isNull,!cut.isEmpty else { return [a] }
        return [
            CGRect(x:a.minX,y:a.minY,width:cut.minX-a.minX,height:a.height),
            CGRect(x:cut.maxX,y:a.minY,width:a.maxX-cut.maxX,height:a.height),
            CGRect(x:cut.minX,y:a.minY,width:cut.width,height:cut.minY-a.minY),
            CGRect(x:cut.minX,y:cut.maxY,width:cut.width,height:a.maxY-cut.maxY)
        ].filter { $0.width>0 && $0.height>0 }
    }

    static func project(_ ordered: [Window], size: CGSize, testWindow: UInt32? = nil, figureOwners: Set<UInt32>? = nil) -> [IceLedge] {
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
            let left=max(0,rect.minX), right=min(size.width,rect.maxX)
            let width=right-left
            guard width>18 else { continue }
            let ledge=CGRect(x:left,y:y,width:width,height:1)
            let topClipped=rect.maxY>y+0.5
            let radius=min(18,max(6,min(rect.height*0.22,width*0.22)))
            let roundLeft = !topClipped && abs(left-rect.minX)<0.5
            let roundRight = !topClipped && abs(right-rect.maxX)<0.5
            var parts=[left...right]
            // Reserve space for the curled ends and titlebar overlap, keeping the menu edge clear.
            var visible=[CGRect(x:left,y:max(0,y-radius-11),width:width,
                                height:min(size.height,y+18)-max(0,y-radius-11))]
            if window.id != testWindow {
                for front in cover where front.intersects(CGRect(x:left,y:y-radius-11,width:width,height:radius+29)) {
                    visible=visible.flatMap { clip($0,excluding:front) }
                    if front.minY<=y+1 && front.maxY>y-1 {
                        parts=parts.flatMap { p in
                            if p.upperBound<=front.minX || p.lowerBound>=front.maxX { return [p] }
                            var rest: [ClosedRange<CGFloat>] = []
                            if front.minX>p.lowerBound+3 { rest.append(p.lowerBound...front.minX) }
                            if front.maxX<p.upperBound-3 { rest.append(front.maxX...p.upperBound) }
                            return rest
                        }
                    }
                    if visible.isEmpty || parts.isEmpty { break }
                }
            }
            if !parts.isEmpty,!visible.isEmpty {
                let figureZone=CGRect(x:left,y:y-23,width:width,height:82)
                let blockers=window.id == testWindow ? [] : cover.filter { $0.intersects(figureZone) }
                let ice=IceLedge(id:window.id,rect:ledge,radius:radius,roundLeft:roundLeft,roundRight:roundRight,
                                 visibleTop:parts,visibleSnow:visible,figureBlockers:blockers,hostsFigures:figureOwners?.contains(window.id) ?? true,
                                 fillsScreen:rect.minX<=14 && rect.maxX>=size.width-14 &&
                                     rect.minY<=max(58,size.height*0.085) && rect.maxY>=size.height-18)
                if window.id == testWindow { result.insert(ice,at:0) } else { result.append(ice) }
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
        let layer: CALayer
        let mask: CAShapeLayer
        let snow: CAShapeLayer
        let shine: CAShapeLayer
        let shade: CAShapeLayer
        let ice: CAShapeLayer
        let bulbs: [CAShapeLayer]
        let figures: CALayer
        var people: [CALayer]
        var placements: [WindowSnowmen.Figure]
    }
    private var banks: [UInt32:Bank] = [:]
    private let root=CALayer()
    private static let portraits = (0..<4).map { makeMan(tint:$0) }
    private struct Lap {
        let started: Double
        let direction: CGFloat
        let sprite: CALayer
        var lastX: CGFloat?
        var paintedAt: Double?
        var ball=PlowSnowball()
    }
    private var laps: [UInt32:Lap] = [:]
    private var launched: Set<UInt32> = []
    private var lastLap: [UInt32:Double] = [:]
    private var relaySprites: [UInt32:CALayer] = [:]
    var relayDockFrame: CGRect?
    var onPlowFinished: ((DockPlowLaunch) -> Void)?
    var plowingWindowIDs: Set<UInt32> { Set(laps.keys) }
    func visiblePlowRadius(on id:UInt32) -> CGFloat? {
        guard let layer=laps[id]?.sprite.sublayers?.first,!layer.isHidden else { return nil }
        return layer.bounds.width/2
    }
    static let truckImage = makeTruck()
    static func truckSprite() -> CALayer {
        let truck=CALayer()
        truck.bounds=CGRect(x:0,y:0,width:33,height:20)
        truck.contents=truckImage
        truck.contentsScale=2
        truck.anchorPoint=CGPoint(x:0.5,y:0.05)
        truck.zPosition=7
        let ball=CALayer()
        ball.contents=PlowSnowball.image
        ball.contentsScale=2
        ball.isHidden=true
        truck.addSublayer(ball)
        return truck
    }
    private static func paintBall(_ ball:PlowSnowball,on truck:CALayer) {
        guard let layer=truck.sublayers?.first else { return }
        let r=ball.radius
        layer.isHidden=r<0.7
        layer.bounds=CGRect(x:0,y:0,width:2*r,height:2*r)
        layer.position=CGPoint(x:truck.bounds.midX+13+r,y:1+r*0.92)
        layer.setAffineTransform(CGAffineTransform(rotationAngle:ball.spin))
    }

    func showRelay(_ samples: [DockPlowLaunch], in frame: CGRect, coveredBy windows:[WindowLedges.Window]) {
        guard !samples.isEmpty || !relaySprites.isEmpty else { return }
        CATransaction.begin();CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        var surviving=Set<UInt32>()
        for sample in samples where frame.contains(sample.point) {
            // Do not paint a falling vehicle over another application's content.
            guard !windows.contains(where:{$0.id != sample.window && $0.rect.contains(sample.point)}) else {continue}
            let sprite=relaySprites[sample.window] ?? Self.truckSprite()
            if sprite.superlayer == nil { root.addSublayer(sprite);relaySprites[sample.window]=sprite }
            sprite.position=CGPoint(x:sample.point.x-frame.minX,y:sample.point.y-frame.minY)
            sprite.setAffineTransform(CGAffineTransform(scaleX:sample.direction,y:1))
            Self.paintBall(sample.ball,on:sprite)
            surviving.insert(sample.window)
        }
        for id in Array(relaySprites.keys) where !surviving.contains(id) {
            relaySprites.removeValue(forKey:id)?.removeFromSuperlayer()
        }
    }
    private var lastScan: Double = -10
    private var lastPaint: Double = -10
    private var ledges: [IceLedge] = []
    private var focus: UInt32?
    private var puffs: [CAShapeLayer] = []
    private var lastSweep: Double = -10
    private var plowPuffTime: [UInt32:Double] = [:]
    private let festiveTints = [CGColor(red:1,green:0.71,blue:0.30,alpha:1),
                                CGColor(red:1,green:0.30,blue:0.44,alpha:1),
                                CGColor(red:0.28,green:0.92,blue:0.66,alpha:1)]
    private let warmTint=CGColor(red:1,green:0.74,blue:0.38,alpha:1)
    var testWindow: UInt32?
    var lightsMode = 0
    func snowmen(on id: UInt32) -> [CGPoint] {
        banks[id]?.people.filter { !$0.isHidden }.map(\.position) ?? []
    }
    func figureStyles(on id: UInt32) -> [WindowSnowmen.Figure] { banks[id]?.placements ?? [] }
    func bankDepth(on id: UInt32) -> CGFloat { banks[id]?.depths.max() ?? 0 }
    func tracked(_ id: UInt32) -> CGRect? { banks[id]?.ledge.rect }
    func wrapsCorners(on id: UInt32) -> Bool {
        guard let bank=banks[id],let path=bank.snow.path else { return false }
        let r=bank.ledge.rect
        let x=r.minX+1.5,y=r.maxX-1.5
        return bank.ledge.roundLeft && bank.ledge.roundRight
            && path.contains(CGPoint(x:x,y:bank.ledge.edge(at:x)-3))
            && path.contains(CGPoint(x:y,y:bank.ledge.edge(at:y)-3))
    }
    func remove() { root.removeFromSuperlayer() }

    init(parent: CALayer) {
        root.frame=parent.bounds
        root.zPosition=3
        parent.addSublayer(root)

    }

    func update(at now: Double, frame: CGRect, force: Bool=false, desktopWindows: [WindowLedges.Window]?=nil) {
        var changed=false
        if force || now-lastScan>=WindowLedges.refreshInterval {
            lastScan=now
            CATransaction.begin();CATransaction.setDisableActions(true)
            if let desktopWindows {
                let local=desktopWindows.map {
                    WindowLedges.Window(id:$0.id,rect:$0.rect.offsetBy(dx:-frame.minX,dy:-frame.minY))
                }
                let screens=NSScreen.screens.map(\.frame)
                var owners=Set<UInt32>()
                if screens.count>1 {
                    let display=screens.first(where:{ $0.contains(CGPoint(x:frame.midX,y:frame.midY)) })
                    func area(_ a:CGRect,_ b:CGRect) -> CGFloat {
                        let rect=a.intersection(b)
                        return rect.isNull ? 0 : rect.width*rect.height
                    }
                    for window in desktopWindows {
                        let roof=window.rect.maxY
                        let touchesTop=screens.filter { roof>$0.minY && roof<=$0.maxY+2 && area($0,window.rect)>0 }
                        let candidates=touchesTop.isEmpty ? screens : touchesTop
                        if let owner=candidates.max(by:{ area($0,window.rect)<area($1,window.rect) }),
                           owner==display { owners.insert(window.id) }
                    }
                }
                ledges=WindowLedges.project(local,size:frame.size,testWindow:testWindow,
                                            figureOwners:screens.count>1 ? owners : nil)
            } else { ledges=WindowLedges.visible(in:frame,testWindow:testWindow) }
            root.frame=CGRect(origin:.zero,size:frame.size)
            let existing=Set((desktopWindows ?? WindowLedges.screenWindows(in:.zero,testWindow:testWindow)).map(\.id))
            launched.formIntersection(existing)
            lastLap=lastLap.filter { existing.contains($0.key) }
            plowPuffTime=plowPuffTime.filter { existing.contains($0.key) }
            let ids=Set(ledges.map(\.id))
            changed=Set(banks.keys) != ids
            for id in Array(banks.keys) where !ids.contains(id) {
                if let gone=banks.removeValue(forKey:id) {
                    gone.layer.removeFromSuperlayer()
                    gone.figures.removeFromSuperlayer()
                    if let pass=laps.removeValue(forKey:id) { pass.sprite.removeFromSuperlayer();launched.remove(id) }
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
                    if old.ledge != ledge || old.figures.frame != root.bounds {
                        changed = true
                        old.ledge=ledge
                        layoutFigures(in:&old)
                    }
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
                    let layer=CALayer(),mask=CAShapeLayer()
                    mask.fillColor=CGColor(gray:0,alpha:1)
                    root.addSublayer(layer)
                    for l in [shade,snow,shine,ice]+bulbs { layer.addSublayer(l) }
                    let starting=(0..<40).map { i in 2.7 + 1.9*abs(sin(CGFloat(i)*0.37+CGFloat(ledge.id%7))) }
                    let figures=CALayer()
                    figures.zPosition=6
                    root.addSublayer(figures)
                    var bank=Bank(ledge:ledge,depths:starting,layer:layer,mask:mask,snow:snow,shine:shine,shade:shade,ice:ice,bulbs:bulbs,
                                  figures:figures,people:[],placements:[])
                    layoutFigures(in:&bank)
                    banks[ledge.id]=bank
                }
            }
            if let selected=ledges.first(where:{ $0.id == testWindow && $0.hasClearRoad })
                         ?? ledges.first(where:{ $0.hostsFigures && self.road($0) != nil }) {
                focus=selected.id
            } else { focus=nil }
            CATransaction.commit()
        }
        updateWindowPlows(at:now,frame:frame)
        if changed || now-lastPaint>=0.09 {
            CATransaction.begin();CATransaction.setDisableActions(true)
            lastPaint=now
            for id in banks.keys {
                guard let bank=banks[id] else { continue }
                let r=bank.ledge.rect
                bank.layer.frame=root.bounds
                if bank.ledge.visibleSnow.count==1, let clear=bank.ledge.visibleSnow.first,
                   clear.minX==r.minX && clear.maxX==r.maxX && clear.minY<=r.minY-bank.ledge.radius-9 &&
                   clear.maxY>=min(root.bounds.maxY,r.minY+14) {
                    bank.layer.mask=nil
                } else {
                    bank.mask.frame=bank.layer.bounds
                    let visible=CGMutablePath()
                    for rect in bank.ledge.visibleSnow { visible.addRect(rect) }
                    bank.mask.path=visible
                    bank.layer.mask=bank.mask
                }
                bank.shade.path=bank.ledge.contour(bank.depths,lift:-1.75)
                bank.snow.path=bank.ledge.contour(bank.depths)
                bank.shine.path=bank.ledge.contour(bank.depths,lift:0.1,rimOnly:true)
                let icicles=CGMutablePath()
                for (idx,depth) in bank.depths.enumerated() where depth>4 && idx%4==1 {
                    let x=r.minX+r.width*CGFloat(idx)/CGFloat(bank.depths.count-1)
                    let y=bank.ledge.edge(at:x)
                    icicles.move(to:CGPoint(x:x-1.8,y:y+1))
                    icicles.addLine(to:CGPoint(x:x+1,y:y-depth*0.85))
                    icicles.addLine(to:CGPoint(x:x+2.0,y:y+1))
                    icicles.closeSubpath()
                }
                bank.ice.path=icicles
                for (figure,person) in zip(bank.placements,bank.people) {
                    let u=min(1,max(0,(figure.x-r.minX)/r.width))
                    let i=min(bank.depths.count-1,Int(u*CGFloat(bank.depths.count-1)))
                    let edge=bank.ledge.edge(at:figure.x)
                    if let y=WindowSnowmen.feet(for:figure,nominal:edge+min(7,bank.depths[i])-0.7,
                                                ledge:r.minY,canvasHeight:root.bounds.height,blockers:bank.ledge.figureBlockers) {
                        person.position=CGPoint(x:figure.x,y:y)
                        person.isHidden=false
                    } else { person.isHidden=true }
                }

                for (kind,lights) in bank.bulbs.enumerated() {
                    lights.isHidden = lightsMode == 0
                    if lightsMode != 0 {
                        let c=lightsMode == 1 ? festiveTints[kind] : warmTint
                        lights.fillColor=c
                        lights.shadowColor=c
                        let dots=CGMutablePath()
                        let count=Int(r.width/21)
                        for i in 0..<count where i%3==kind {
                            let x=r.minX+10+CGFloat(i)*21
                            dots.addEllipse(in:CGRect(x:x,y:bank.ledge.edge(at:x+2)-4,width:4,height:5))
                        }
                        lights.path=dots
                        lights.opacity=Float(0.78+0.20*sin(now*2.2+Double(kind)*2))
                    }
                }
            }
            CATransaction.commit()
        }
    }

    private func layoutFigures(in bank: inout Bank) {
        bank.figures.frame=root.bounds
        let ledge=bank.ledge
        bank.placements=WindowSnowmen.figures(id:ledge.id,top:ledge.rect.minY,spans:ledge.visibleTop,
                                             canvasHeight:root.bounds.height,blockers:ledge.figureBlockers)
        if !ledge.hostsFigures { bank.placements=[] }
        while bank.people.count<bank.placements.count {
            let part=CALayer()
            part.anchorPoint=CGPoint(x:0.5,y:0.026)
            part.contentsGravity = .resizeAspect
            part.contentsScale=2
            bank.figures.addSublayer(part)
            bank.people.append(part)
        }
        while bank.people.count>bank.placements.count { bank.people.removeLast().removeFromSuperlayer() }
        for (placement,part) in zip(bank.placements,bank.people) {
            part.contents=Self.portraits[placement.tint]
            part.bounds=CGRect(x:0,y:0,width:placement.width,height:placement.height)
        }
    }

    private func road(_ ledge:IceLedge) -> ClosedRange<CGFloat>? {
        guard ledge.hostsFigures,let span=ledge.mainSpan,span.upperBound-span.lowerBound>=38 else {return nil}
        return (span.lowerBound+2)...(span.upperBound-2)
    }

    private func begin(_ id:UInt32,at now:Double,direction:CGFloat) {
        let sprite=Self.truckSprite()
        sprite.setAffineTransform(CGAffineTransform(scaleX:direction,y:1))
        root.addSublayer(sprite)
        laps[id]=Lap(started:now,direction:direction,sprite:sprite)
        launched.insert(id)
    }

    @discardableResult
    func startWindowPlow(at now:Double) -> Bool {
        guard let id=focus, let bank=banks[id], road(bank.ledge) != nil else { return false }
        // A manual click on a window already plowing should not duplicate its truck.
        if laps[id]==nil { begin(id,at:now,direction:1) }
        return true
    }

    private func updateWindowPlows(at now:Double, frame:CGRect) {
        CATransaction.begin();CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for ledge in ledges {
            guard let span=road(ledge),var bank=banks[ledge.id] else {continue}
            let id=ledge.id,r=ledge.rect
            if laps[id]==nil {
                let enough=(bank.depths.max() ?? 0)>7.6 && bank.depths.reduce(0,+)>155
                guard !launched.contains(id) || (enough && now-(lastLap[id] ?? now)>5) else {continue}
                let dock=relayDockFrame
                let right=span.upperBound+frame.minX,left=span.lowerBound+frame.minX
                let direction:CGFloat = !ledge.fillsScreen && dock.map { left >= $0.minX && left <= $0.maxX && (right >= $0.maxX-17 || right < $0.minX) } == true ? -1:1
                begin(id,at:now,direction:direction)
            }
            guard var pass=laps[id] else { continue }
            let start=pass.direction>0 ? span.lowerBound : span.upperBound
            let end=pass.direction>0 ? span.upperBound : span.lowerBound
            let duration=WinterMotion.duration(distance:abs(end-start),minimum:1.4)
            let progress=CGFloat(min(1,max(0,(now-pass.started)/duration)))
            let x=start+(end-start)*progress
            let y=ledge.edge(at:x)+1.6
            pass.sprite.isHidden=false
            pass.sprite.position=CGPoint(x:x,y:y)
            func bin(_ x:CGFloat)->Int {
                min(bank.depths.count-1,max(0,Int((x-r.minX)/r.width*CGFloat(bank.depths.count-1))))
            }
            let a=bin(pass.lastX ?? start),b=bin(x)
            var swept:CGFloat=0
            for i in min(a,b)...max(a,b) {
                swept+=max(0,bank.depths[i]-0.6);bank.depths[i]=min(0.6,bank.depths[i])
            }
            let elapsed=CGFloat(max(0,min(0.2,now-(pass.paintedAt ?? pass.started))))
            pass.ball.roll(swept:swept*0.64,distance:abs(x-(pass.lastX ?? start)),dt:elapsed)
            Self.paintBall(pass.ball,on:pass.sprite)
            pass.lastX=x;pass.paintedAt=now;laps[id]=pass;banks[id]=bank
            if swept>0.9 && now-(plowPuffTime[id] ?? -10)>0.08 {
                plowPuffTime[id]=now
                emitSnow(x:x+12*pass.direction,y:r.minY+2,toward:pass.direction,count:4)
            }
            if progress>=1 {
                let point=CGPoint(x:x+frame.minX,y:y+frame.minY)
                if !ledge.fillsScreen,let dock=relayDockFrame,
                   DockPlowLaunch.canLand(from:point,on:dock) {
                    onPlowFinished?(DockPlowLaunch(window:id,point:point,direction:pass.direction,ball:pass.ball))
                }
                laps.removeValue(forKey:id)?.sprite.removeFromSuperlayer()
                lastLap[id]=now
            }
        }
        for id in Array(laps.keys) where banks[id].flatMap({road($0.ledge)})==nil {
            laps.removeValue(forKey:id)?.sprite.removeFromSuperlayer()
            launched.remove(id)
        }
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
            guard max(from.y,to.y)>=r.minY-ledge.radius-6, min(from.y,to.y)<=r.minY+radius,
                  max(from.x,to.x)>=r.minX-radius,min(from.x,to.x)<=r.maxX+radius,
                  var bank=banks[ledge.id] else { continue }
            let left=min(from.x,to.x)-radius*0.5
            let right=max(from.x,to.x)+radius*0.5
            var moved:CGFloat=0
            for i in bank.depths.indices {
                let x=r.minX+CGFloat(i)*r.width/CGFloat(bank.depths.count-1)
                let y=ledge.edge(at:x)
                guard x>=left,x<=right,ledge.exposed(x,y),
                      max(from.y,to.y)>=y-6,min(from.y,to.y)<=y+radius else { continue }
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
        for l in ledges where x>l.rect.minX && x<l.rect.maxX {
            let y=l.edge(at:x)
            guard from>=y,to<y,l.exposed(x,y),var bank=banks[l.id] else { continue }
            let idx=min(bank.depths.count-1,Int((x-l.rect.minX)/l.rect.width*CGFloat(bank.depths.count)))
            SnowProfile.deposit(0.66,into:&bank.depths,bin:idx)
            banks[l.id]=bank
            return y
        }
        return nil
    }

    private static func makeMan(tint: Int) -> CGImage? {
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
        let black=color(0.05,0.10,0.20)
        let trims=[color(0.82,0.14,0.24),color(0.15,0.57,0.68),color(0.23,0.55,0.31),color(0.69,0.32,0.64)]
        let red=trims[tint]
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
