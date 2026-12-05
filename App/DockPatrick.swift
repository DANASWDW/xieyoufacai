import CoreGraphics
import Foundation

/// One actor, one order, one shared-road reservation. Rooftop scenes do not
/// reserve the road. Countdown uses active animation time, not wall clock.
struct DockPatrick {
    enum Phase: CaseIterable { case idle, descending, outbound, buying, returning, ascending, eating, spinning }
    static let meal: CGFloat = 60
    static let spin: CGFloat = 15
    static let rest: CGFloat = 180
    static let descent: CGFloat = 2.8
    static let ascent: CGFloat = 3.15
    static let order: CGFloat = 2.8
    static let firstTrip: CGFloat = 10
    static let speed: CGFloat = 42

    private(set) var phase: Phase = .idle
    private(set) var age: CGFloat = 0
    private(set) var delay = firstTrip
    private(set) var orders = 0
    private(set) var loops = 0
    var wantsRoad: Bool { delay<=0 && phase == .idle }
    var onRoad: Bool { [.descending,.outbound,.buying,.returning,.ascending].contains(phase) }
    var hasBurger: Bool { [.returning,.ascending,.eating].contains(phase) }
    var bites: Int { phase == .eating ? min(5,Int(age/10)) : 0 }
    var turns: CGFloat { phase == .spinning ? min(3,age/Self.spin*3) : 0 }
    var chew: CGFloat {
        guard phase == .eating else { return 0 }
        let t=age.truncatingRemainder(dividingBy:10)
        return max(0,1-abs(t-0.85)/0.85)
    }

    private mutating func change(to next: Phase) { phase=next; age=0 }
    static func walkDuration(distance: CGFloat) -> CGFloat { max(1.1,abs(distance)/speed) }
    mutating func step(_ dt: CGFloat, distance: CGFloat, roadClear: Bool) {
        if phase == .idle {
            delay=max(0,delay-dt)
            if wantsRoad && roadClear { change(to:.descending) }
            return
        }
        age+=dt
        switch phase {
        case .idle: break
        case .descending: if age>=Self.descent { change(to:.outbound) }
        case .outbound: if age>=Self.walkDuration(distance:distance) { change(to:.buying) }
        case .buying:
            if age>=Self.order { orders+=1;change(to:.returning) }
        case .returning: if age>=Self.walkDuration(distance:distance)*1.2 { change(to:.ascending) }
        case .ascending: if age>=Self.ascent { change(to:.eating) }
        case .eating: if age>=Self.meal { change(to:.spinning) }
        case .spinning:
            if age>=Self.spin { loops+=1;delay=Self.rest;change(to:.idle) }
        }
    }

    static func hoverFeet(base: CGFloat, scale: CGFloat, time: CGFloat) -> CGFloat {
        // The rock antenna reaches 39 points. Even at the lowest point he
        // floats above it, in the same lane as the other glowing displays.
        base + scale*(59+2.25*sin(time*1.55))
    }

    struct Pose {
        let x: CGFloat, y: CGFloat
        let gait: CGFloat
        let facing: CGFloat
    }

    func pose(home: CGFloat, sidewalk: CGFloat, shop: CGFloat, roof: CGFloat, ground: CGFloat) -> Pose {
        let duration=Self.walkDuration(distance:shop-sidewalk)
        func ratio(_ end: CGFloat) -> CGFloat { min(1,max(0,age/end)) }
        func ease(_ end: CGFloat) -> CGFloat { let t=ratio(end);return t*t*(3-2*t) }
        switch phase {
        case .idle,.eating: return .init(x:home,y:roof,gait:0,facing:1)
        case .spinning:
            return .init(x:home,y:roof+19*sin(.pi*ratio(Self.spin)),gait:0,facing:1)
        case .descending:
            let t=ease(Self.descent)
            return .init(x:home+(sidewalk-home)*t,y:roof+(ground-roof)*t,gait:0,facing:1)
        case .outbound:
            let t=ratio(duration)
            return .init(x:sidewalk+(shop-sidewalk)*t,y:ground,gait:t*abs(shop-sidewalk)/22,facing:1)
        case .buying: return .init(x:shop,y:ground,gait:0,facing:1)
        case .returning:
            let t=ratio(duration*1.2)
            return .init(x:shop+(sidewalk-shop)*t,y:ground,gait:t*abs(shop-sidewalk)/22,facing:-1)
        case .ascending:
            let t=ease(Self.ascent)
            return .init(x:sidewalk+(home-sidewalk)*t,y:ground+(roof-ground)*t,gait:0,facing:-1)
        }
    }
}
