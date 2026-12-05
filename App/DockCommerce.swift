import AppKit

/// Civil clock slots recur every hour while the scene is running. Missed slots
/// during sleep are skipped; a slot seen with a vehicle present waits for the road.
struct DockPostalClock {
    static let minutes: Set<Int> = [3,6,9,15,25,37,39,58]
    private var lastMinute: Int?
    mutating func due(at date: Date, calendar: Calendar = .current) -> Bool {
        let stamp=Int(floor(date.timeIntervalSince1970/60))
        guard lastMinute != stamp else { return false }
        lastMinute=stamp
        return Self.minutes.contains(calendar.component(.minute,from:date))
    }
}

/// Independent two-minute trips for each side, staggered so both groups are
/// visible. When the renderer skips time, only the most recent trip is due.
struct DockBurgerClock {
    enum Side: Int, CaseIterable { case right, left }
    static let period: CGFloat=120
    static let firstDue: [CGFloat]=[2,6]
    private var next=firstDue
    mutating func due(through elapsed: CGFloat) -> [Side] {
        var trips:[Side]=[]
        for side in Side.allCases {
            let i=side.rawValue
            guard elapsed>=next[i] else { continue }
            next[i]+=Self.period*(1+floor((elapsed-next[i])/Self.period))
            trips.append(side)
        }
        return trips
    }
}

struct DockCommerce {
    struct Home {
        let id: Int
        let fromLeft: Bool
        let x: CGFloat
        let style: Int
    }
    static func homes(width: CGFloat) -> [Home] {
        guard width>=240 else { return [] }
        let unit=min(1,max(0.31,width/1050))
        let offsets: [CGFloat] = width>=530 ? [35,61,87].map { max(23,$0*unit) } : [22,38]
        return [true,false].flatMap { left in
            offsets.enumerated().map { i,x in
                Home(id:(left ? 0 : offsets.count)+i,fromLeft:left,x:left ? x : width-x,
                     style:i+(left ? 0 : 3))
            }
        }
    }
    static let doorTime: CGFloat=0.72
    static let doorstepDepth: CGFloat=3.4
    struct Layout {
        let width: CGFloat
        let shop: CGFloat
        let mailbox: CGFloat
        var unit: CGFloat { min(1,max(0.31,width/1050)) }
        var left: CGFloat { max(20,width*0.12) }
        var right: CGFloat { min(width-20,width*0.88) }
        var speed: CGFloat { 87*unit }
        var head: CGFloat { shop+25*unit }
        var spacing: CGFloat { 26*unit }
        var homes: [Home] { DockCommerce.homes(width:width) }
    }
    enum Phase { case departing, incoming, joining, line, counter, eating, returning, entering }
    struct Customer {
        let actor: DockResident
        let fromLeft: Bool
        let home: Int
        var phase: Phase
        var x: CGFloat
        var depth: CGFloat
        var facing: CGFloat
        var steps: CGFloat=0
        var age: CGFloat=0
    }
    struct Poster {
        let actor: DockResident
        var t: CGFloat=0
        func timing(_ layout: Layout) -> CGFloat {
            max(0.4,(layout.mailbox-layout.left)/layout.speed)
        }
        func approach(_ layout: Layout) -> CGFloat { layout.mailbox-10*layout.unit }
        func hatch(_ layout: Layout) -> CGFloat {
            let p=t-timing(layout)
            return min(1,max(0,p/0.27),max(0,(1.62-p)/0.39))
        }
    }

    private(set) var customers: [Customer]=[]
    private(set) var poster: Poster?
    private(set) var mailPending=0
    private(set) var served=0
    private(set) var servedActors: Set<DockResident>=[]
    private(set) var returnedActors: Set<DockResident>=[]
    private var tripsForActor: [DockResident:Int]=[:]
    // Patrick has his own rooftop-to-counter route. Everyone else rotates here.
    static let rotatingBuyers=Set(DockResident.allCases.filter { $0 != .star })
    private(set) var mailed=0
    private(set) var returned=0
    private var width: CGFloat=0
    private var wave: CGFloat=0
    private var afterVehicle=false
    private var burgerClock=DockBurgerClock()
    private var groupSize=[0,0]
    private var nextMember: [CGFloat]=[0,0]
    private var postal=DockPostalClock()
    private var random: UInt64
    init(seed: UInt64 = .random(in:1...UInt64.max)) { random=max(1,seed) }
    var actors: Set<DockResident> {
        var ids=Set(customers.map(\.actor))
        if let poster { ids.insert(poster.actor) }
        return ids
    }
    func door(_ home: Int) -> CGFloat {
        customers.filter { $0.home==home && ($0.phase == .departing || $0.phase == .entering) }
            .map { min(1,$0.age/0.18,(Self.doorTime-$0.age)/0.22) }
            .max() ?? 0
    }
    private static func isAtDoor(_ person: Customer) -> Bool {
        person.phase == .departing || person.phase == .entering
    }
    private mutating func chooseCustomer(left: Bool, homes: [Home], avoid: Set<DockResident>) -> (DockResident,Home)? {
        guard !homes.isEmpty else { return nil }
        let available=homes.filter { $0.fromLeft==left }
        guard !available.isEmpty else { return nil }
        let blocked=actors.union(avoid)
        let occupiedDoors=Set(customers.filter(Self.isAtDoor).map(\.home))
        var open:[(DockResident,Home)]=[]
        for r in DockResident.allCases where Self.rotatingBuyers.contains(r) && !blocked.contains(r) {
            guard (r.rawValue%2==0)==left else { continue }
            let home=available[(r.rawValue/2)%available.count]
            if !occupiedDoors.contains(home.id) { open.append((r,home)) }
        }
        guard let priority=open.map({tripsForActor[$0.0,default:0]}).min() else { return nil }
        let first=open.filter { tripsForActor[$0.0,default:0]==priority }
        return first[pick(first.count)]
    }
    private mutating func pick(_ n: Int) -> Int {
        random ^= random << 13; random ^= random >> 7; random ^= random << 17
        return Int(random % UInt64(n))
    }
    private mutating func choose(avoiding external: Set<DockResident>) -> DockResident? {
        let blocked=actors.union(external)
        let pool=DockResident.allCases.filter { $0 != .crab && !blocked.contains($0) }
        return pool.isEmpty ? nil : pool[pick(pool.count)]
    }
    private static func walk(_ person: inout Customer, to target: CGFloat, amount: CGFloat, unit: CGFloat) {
        let delta=target-person.x
        let move=min(abs(delta),amount)
        if move>0.001 {
            person.x += delta>0 ? move : -move
            person.facing = delta>0 ? 1 : -1
            person.steps += move/(ResidentStride.stepDistance*unit*0.70)
        }
    }
    mutating func step(_ dt: CGFloat, layout: Layout, date: Date, elapsed: CGFloat, vehicle: Bool,
                       avoid: Set<DockResident> = [], pauseAdmissions: Bool = false) -> Bool {
        guard layout.width>=240 else { return false }
        if postal.due(at:date) { mailPending=min(mailPending+1,8) }
        if abs(width-layout.width)>0.5 || (width>=530) != (layout.width>=530) {
            width=layout.width
            customers.removeAll()
            if poster != nil { mailPending=min(mailPending+1,8); poster=nil }
        }
        for side in burgerClock.due(through:elapsed) where groupSize[side.rawValue]==0 {
            groupSize[side.rawValue]=2+pick(2)
            nextMember[side.rawValue]=elapsed
        }
        if vehicle {
            afterVehicle=true
            return false
        }
        if afterVehicle {
            wave=0; afterVehicle=false
        }
        wave+=dt
        let cap=layout.width>=780 ? 7 : 4
        let homes=layout.homes
        let districtEdge=(homes.last(where: { $0.fromLeft })?.x ?? layout.left)+18*layout.unit
        func districtBlend(_ x: CGFloat,_ left: Bool) -> CGFloat {
            let distance=(left ? x : layout.width-x)-districtEdge
            return min(1,max(0,distance/(46*layout.unit)))
        }
        for side in DockBurgerClock.Side.allCases {
            let i=side.rawValue
            guard !pauseAdmissions,groupSize[i]>0, elapsed>=nextMember[i] else { continue }
            let slots=customers.filter { [.departing,.incoming,.joining,.line].contains($0.phase) }.count
            let left=side == .left
            if slots<cap,let (actor,home)=chooseCustomer(left:left,homes:homes,avoid:avoid) {
                customers.append(.init(actor:actor,fromLeft:left,home:home.id,phase:.departing,
                                       x:home.x,depth:Self.doorstepDepth,facing:left ? 1 : -1))
                groupSize[i]-=1
                nextMember[i]=elapsed+0.66
            }
        }
        let counterBusy=customers.contains { $0.phase == .counter }
        var nextSpot=layout.head
        for i in customers.indices {
            var p=customers[i]
            p.age+=dt
            let travel=dt*layout.speed
            let homeX=homes[p.home].x
            func occupiedByAnother() -> Bool {
                customers.contains { $0.actor != p.actor && $0.home==p.home && Self.isAtDoor($0) }
            }
            switch p.phase {
            case .departing:
                let progress=min(1,p.age/Self.doorTime)
                p.depth=Self.doorstepDepth*(1-progress)
                p.steps+=dt*ResidentStride.stepRate
                if progress>=1 { p.phase = .incoming; p.age=0 }
                nextSpot += layout.spacing
            case .incoming:
                // Left arrivals pass behind the line before merging at its tail.
                let merge=nextSpot+(p.fromLeft ? layout.spacing*0.48 : 0)
                Self.walk(&p,to:merge,amount:travel,unit:layout.unit)
                let lane:CGFloat=p.fromLeft ? 23 : 15
                p.depth=lane*districtBlend(p.x,p.fromLeft)
                if abs(p.x-merge)<0.35 {
                    p.phase = .joining
                    p.facing = -1
                }
                nextSpot += layout.spacing
            case .joining:
                p.depth=max(7,p.depth-dt*26)
                Self.walk(&p,to:nextSpot,amount:travel*0.56,unit:layout.unit)
                if p.depth<=7 && abs(p.x-nextSpot)<0.4 { p.phase = .line; p.facing = -1 }
                nextSpot=max(nextSpot,p.x)+layout.spacing
            case .line:
                Self.walk(&p,to:nextSpot,amount:travel*0.62,unit:layout.unit)
                p.facing = -1
                if !counterBusy && abs(nextSpot-layout.head)<0.1 && abs(p.x-layout.head)<0.4 {
                    p.phase = .counter; p.age=0
                }
                nextSpot=max(nextSpot,p.x)+layout.spacing
            case .counter:
                Self.walk(&p,to:layout.shop,amount:travel*0.62,unit:layout.unit)
                p.depth=min(12,p.depth+dt*12)
                if p.age>=1.85+CGFloat(p.actor.rawValue%4)*0.12 && abs(p.x-layout.shop)<0.5 {
                    p.phase = .eating; p.age=0
                    served+=1
                    servedActors.insert(p.actor)
                    tripsForActor[p.actor,default:0]+=1
                }
            case .eating:
                p.depth=max(-5,p.depth-dt*44)
                if p.fromLeft { p.depth=max(p.depth,-5*districtBlend(p.x,true)) }
                let loopX=max(layout.left+7*layout.unit,layout.shop-135*layout.unit)
                let target=p.fromLeft ? homeX : loopX
                Self.walk(&p,to:target,amount:travel*0.78,unit:layout.unit)
                if abs(p.x-target)<=0.35 {
                    if !p.fromLeft { p.phase = .returning; p.age=0 }
                    else if !occupiedByAnother() { p.phase = .entering; p.age=0 }
                }
            case .returning:
                let lane=30*districtBlend(p.x,false)
                p.depth=min(lane,p.depth+dt*44)
                if p.age>0.35 { Self.walk(&p,to:homeX,amount:travel*0.84,unit:layout.unit) }
                if abs(p.x-homeX)<=0.35,!occupiedByAnother() { p.phase = .entering; p.age=0 }
            case .entering:
                p.depth=Self.doorstepDepth*min(1,p.age/Self.doorTime)
                p.steps+=dt*ResidentStride.stepRate
            }
            customers[i]=p
        }
        let finished=customers.count
        returnedActors.formUnion(customers.filter { $0.phase == .entering && $0.age>=Self.doorTime }.map(\.actor))
        customers.removeAll { $0.phase == .entering && $0.age>=Self.doorTime }
        returned+=finished-customers.count
        if var trip=poster {
            trip.t+=dt
            if trip.t>=2*trip.timing(layout)+1.82 { poster=nil; mailed+=1 }
            else { poster=trip }
        } else if !pauseAdmissions,mailPending>0,wave<28,let actor=choose(avoiding:avoid) {
            mailPending-=1; poster=Poster(actor:actor)
        }
        return (!pauseAdmissions && wave<28) || !customers.isEmpty || poster != nil
    }
}
