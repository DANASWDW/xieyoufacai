import CoreGraphics

/// Independent back-of-Dock route; elapsed time advances only with the winter scene.
struct DockSandyRoute {
    enum Phase: Equatable { case hover, descend, firstWalk, secondWalk, returnHome }
    struct Pose {
        let phase: Phase
        let x: CGFloat
        let lift: CGFloat
        let facing: CGFloat
        let gait: CGFloat
        var walks: Bool { phase == .firstWalk || phase == .secondWalk }
    }
    let width: CGFloat
    let home: CGFloat
    let seed: UInt64
    static let hoverTime: CGFloat = 10
    static let descent: CGFloat = 2.15
    static let ascent: CGFloat = 3.45
    static let walkingSpeed: CGFloat = 19
    private var edgeInset: CGFloat { min(36,width*0.2) }
    var left: CGFloat { edgeInset }
    var right: CGFloat { max(left,width-edgeInset) }
    private var origin: CGFloat { min(right,max(left,home)) }

    // A repeatable choice per cycle prevents direction changing mid-walk.
    func startsLeft(_ cycle: Int) -> Bool {
        var v=seed &+ UInt64(cycle) &* 0x9e3779b97f4a7c15
        v=(v ^ (v >> 30)) &* 0xbf58476d1ce4e5b9
        v=(v ^ (v >> 27)) &* 0x94d049bb133111eb
        return ((v ^ (v >> 31)) & 1)==0
    }

    func duration(_ cycle: Int) -> CGFloat {
        let first=startsLeft(cycle) ? left : right
        let length=abs(first-origin)+right-left
        return Self.hoverTime+Self.descent+length/Self.walkingSpeed+Self.ascent
    }

    func pose(cycle: Int, elapsed: CGFloat) -> Pose {
        let firstLeft=startsLeft(cycle)
        let dir: CGFloat=firstLeft ? -1 : 1
        let first=firstLeft ? left : right, second=firstLeft ? right : left
        let firstTime=abs(origin-first)/Self.walkingSpeed
        let secondTime=(right-left)/Self.walkingSpeed
        var t=max(0,elapsed)
        func ease(_ v: CGFloat) -> CGFloat { let p=min(1,max(0,v));return p*p*(3-2*p) }
        if t<Self.hoverTime { return .init(phase:.hover,x:origin,lift:1,facing:1,gait:0) }
        t-=Self.hoverTime
        if t<Self.descent { return .init(phase:.descend,x:origin,lift:1-ease(t/Self.descent),facing:dir,gait:0) }
        t-=Self.descent
        if t<firstTime { return .init(phase:.firstWalk,x:origin+dir*t*Self.walkingSpeed,lift:0,facing:dir,gait:t*6) }
        t-=firstTime
        if t<secondTime { return .init(phase:.secondWalk,x:first-dir*t*Self.walkingSpeed,lift:0,facing:-dir,gait:t*6) }
        t-=secondTime
        let f=ease(t/Self.ascent)
        return .init(phase:.returnHome,x:second+(origin-second)*f,lift:f,facing:dir,gait:0)
    }

    static let pickupGap: CGFloat = 1.12
    static let flightTime: CGFloat = 0.62
    static let ambientInterval: CGFloat = 1.18
    static let ambientLifetime: CGFloat = 1.34
}
