import AppKit

enum DockResident: Int, CaseIterable {
    case sponge, star, squid, crab, plankton, sandy, gary, pearl, karen, larry, puff, bubbleBass, mermaidMan, barnacleBoy, flyingDutchman, frenchNarrator, fish
    case squilliam, doodleBob, manRay, dirtyBubble, bubbleBuddy, jenkins, grandma, spot, strangler, kingNeptune, kevin, fred
    var isGuestSprite: Bool { rawValue >= Self.squilliam.rawValue }
    var home: Int {
        switch self {
        case .star: return 0
        case .squid,.squilliam: return 1
        case .sponge,.gary,.grandma,.doodleBob: return 2
        case .crab,.pearl,.larry,.bubbleBass,.fred,.strangler: return 3
        case .plankton,.karen,.spot,.dirtyBubble: return 4
        case .sandy,.puff,.jenkins,.kevin: return 5
        default: return 6
        }
    }
}

struct ResidentStride {
    static let walkingSpeed: CGFloat = 96
    static let stepDistance: CGFloat = 46
    static var stepRate: CGFloat { walkingSpeed/stepDistance }
    let sine: CGFloat
    let cosine: CGFloat
    init(_ steps: CGFloat) {
        let phase=steps*CGFloat.pi
        sine=sin(phase)
        cosine=cos(phase)
    }
    var torsoLift: CGFloat { 0.17+0.56*abs(sine) }
    var torsoShift: CGFloat { 0.52*cosine }
    var clothFlutter: CGFloat { sine*0.8+cosine*0.44 }
    func footX(_ side: CGFloat)->CGFloat { side*cosine*3.7 }
    func footY(_ side: CGFloat)->CGFloat { max(0,side*sine)*2.4 }
    func handX(_ side: CGFloat)->CGFloat { -side*cosine*3.0 }
    func handY(_ side: CGFloat)->CGFloat { max(0,-side*sine)*1.35 }
}

struct DockNeighborhood {
    struct Trip {
        let resident: DockResident
        let source: Int
        let destination: Int
        let goal: CGFloat
        let sourceX: CGFloat
        let destinationX: CGFloat
        let outTime: CGFloat
        let backTime: CGFloat
        let lane: Int
        let start: CGFloat
        let host: DockResident?
        static let doorTime: CGFloat = 0.55
        var threshold: CGFloat { Self.doorTime+outTime+backTime }
        var finish: CGFloat { threshold+Self.doorTime }
        func door(_ building: Int, now: CGFloat) -> CGFloat {
            let t=now-start
            func swing(_ v: CGFloat) -> CGFloat {
                guard v>=0,v<=Self.doorTime else { return 0 }
                return sin(.pi*v/Self.doorTime)
            }
            let hostExit: CGFloat = host != nil && building==destination ? swing(t-threshold+0.72) : 0
            return max(hostExit,building==source ? swing(t) : 0,building==destination ? swing(t-threshold) : 0)
        }
        func pose(at now: CGFloat) -> (x: CGFloat, depth: CGFloat, facing: CGFloat, opacity: CGFloat, gait: CGFloat) {
            let t=now-start
            let a=Self.doorTime
            let exitDirection: CGFloat = goal>=sourceX ? 1 : -1
            let returnDirection: CGFloat = destinationX>=goal ? 1 : -1
            let depth=CGFloat(lane)*5.0+1.0
            if t<a {
                let p=max(0,t/a)
                return (sourceX,depth*p,exitDirection,min(1,p*1.7),p*a*ResidentStride.stepRate)
            }
            if t<a+outTime {
                let p=(t-a)/outTime
                return (sourceX+(goal-sourceX)*p,depth,exitDirection,1,p*abs(goal-sourceX)/ResidentStride.stepDistance)
            }
            if t<threshold {
                let p=(t-a-outTime)/backTime
                return (goal+(destinationX-goal)*p,depth,returnDirection,1,p*abs(goal-destinationX)/ResidentStride.stepDistance)
            }
            let p=min(1,max(0,(t-threshold)/a))
            return (destinationX,depth*(1-p),returnDirection,1-p,p*a*ResidentStride.stepRate)
        }
    }

    enum Turn { case people, vehicle }
    private(set) var turn: Turn = .people
    private(set) var trips: [Trip] = []
    private var indoors=DockResident.allCases.map(\.home)
    private(set) var now: CGFloat=0
    private var wave: CGFloat=0
    private var nextDeparture: CGFloat=0.36
    private var sawVehicle=false
    private var rng: UInt64
    private var width: CGFloat=0
    private var queue: [DockResident]=[]
    init(seed: UInt64 = .random(in:1...UInt64.max)) { rng=max(1,seed) }
    private mutating func pick(_ count: Int) -> Int {
        rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
        return Int(rng % UInt64(count))
    }
    private mutating func newQueue() {
        queue=DockResident.allCases
        for i in stride(from:queue.count-1,through:1,by:-1) {
            let j=pick(i+1)
            queue.swapAt(i,j)
        }
    }

    var actors: Set<DockResident> { Set(trips.flatMap { [$0.resident]+($0.host.map { [$0] } ?? []) }) }

    mutating func step(_ dt: CGFloat, centers: [CGFloat], width newWidth: CGFloat, vehicle: Bool,
                       avoid: Set<DockResident> = [], pauseAdmissions: Bool = false) -> Bool {
        now+=dt
        if abs(newWidth-width)>0.5 {
            trips.removeAll(); width=newWidth
        }
        for trip in trips where now>=trip.start+trip.finish { indoors[trip.resident.rawValue]=trip.destination }
        trips.removeAll { now >= $0.start+$0.finish }
        guard centers.count==7,width>=240 else { return false }
        if vehicle { sawVehicle=true }
        if turn == .vehicle {
            guard sawVehicle,!vehicle else { return false }
            turn = .people; wave=0; nextDeparture=0.34; sawVehicle=false
        }
        guard !vehicle else { return false }
        if pauseAdmissions { return !trips.isEmpty }
        wave+=dt
        if wave>7.0 {
            if trips.isEmpty { turn = .vehicle; return false }
            return true
        }
        guard wave>=nextDeparture else { return true }
        guard let lane=(0..<4).first(where:{ i in !trips.contains(where:{ $0.lane==i }) }) else { return true }
        let busy=actors.union(avoid)
        let doors=Set(trips.flatMap { [$0.source,$0.destination] })
        if queue.isEmpty { newQueue() }
        guard let idx=queue.firstIndex(where:{
            !busy.contains($0) && !doors.contains(indoors[$0.rawValue]) && !doors.contains($0.home)
        }) else { return true }
        let resident=queue.remove(at:idx), source=indoors[resident.rawValue]
        let endInset: CGFloat = 32
        let goal: CGFloat = pick(2)==0 ? endInset : width-endInset
        let visiting=source==resident.home && pick(3)==0
        let neighbors=DockResident.allCases.filter {
            $0 != resident && !busy.contains($0) && indoors[$0.rawValue] != source &&
            !doors.contains(indoors[$0.rawValue]) && abs(indoors[$0.rawValue]-source)<=2
        }
        let host: DockResident? = visiting && !neighbors.isEmpty ? neighbors[pick(neighbors.count)] : nil
        let destination=host.map { indoors[$0.rawValue] } ?? resident.home
        let speed=ResidentStride.walkingSpeed
        trips.append(Trip(resident:resident,source:source,destination:destination,goal:goal,
                          sourceX:centers[source],destinationX:centers[destination],
                          outTime:max(0.25,abs(goal-centers[source])/speed),
                          backTime:max(0.25,abs(goal-centers[destination])/speed),
                          lane:lane,start:now,host:host))
        nextDeparture=wave+1.8+CGFloat(pick(5))*0.10
        return true
    }

    func door(_ index: Int) -> CGFloat { trips.map { $0.door(index,now:now) }.max() ?? 0 }
}
