import CoreGraphics

enum DockWeather {
    static let period: CGFloat=60
    static let cycle: CGFloat=120
    struct Leaf {
        let position: CGPoint
        let angle: CGFloat
        let scale: CGFloat
        let opacity: CGFloat
        let tint: Int
    }

    static func phase(_ t: CGFloat) -> CGFloat { max(0,t).truncatingRemainder(dividingBy:period) }

    // Positive means the wind originates at the left edge and blows right.
    static func direction(at time: CGFloat) -> CGFloat {
        max(0,time).truncatingRemainder(dividingBy:cycle)<period ? 1 : -1
    }

    static func gust(at time: CGFloat, x: CGFloat) -> CGFloat {
        let fraction=min(1,max(0,x))
        let sign=direction(at:time)
        let fromEdge=sign>0 ? fraction : 1-fraction
        let t=phase(time)
        func smooth(_ v: CGFloat) -> CGFloat {
            let k=max(0,min(1,v))
            return k*k*(3-2*k)
        }
        let rise=smooth((t-fromEdge*0.95)/0.72)
        let fall=smooth((period-t)/0.82)
        let rolling=(1+sin((t-fromEdge*1.1)*1.19))/2
        let texture=sin(time*5.4-fraction*5.0)
        return sign*rise*fall*(0.64+0.31*rolling+0.05*texture)
    }

    static func snowDrift(at time: CGFloat,x: CGFloat,radius: CGFloat) -> CGFloat {
        gust(at:time,x:x)*(128+radius*53)
    }

    static func buildingAngle(at time: CGFloat, x: CGFloat, index: Int) -> CGFloat {
        let air=gust(at:time,x:x)
        return -air*(3.34+0.94*sin(time*3.35+CGFloat(index)*1.13))
    }

    static func snowmanAngle(at time: CGFloat, x: CGFloat, index: Int) -> CGFloat {
        let idle=sin(time*2.06+CGFloat(index)*1.08)*1.23
        let air=gust(at:time,x:x)
        return max(-2.25,min(2.25,idle-air*0.79))
    }

    struct GroundLeaf: Equatable {
        let id: Int
        let fraction: CGFloat
        let tilt: CGFloat
        let scale: CGFloat
        let tint: Int
    }

    private struct Flight {
        let id: Int
        let start: CGFloat
        let duration: CGFloat
        let rightward: Bool
        let end: CGFloat
        let landing: Bool
        let height: CGFloat
        let scale: CGFloat
        let tint: Int
        let tilt: CGFloat
        var landedAt: CGFloat { start+duration*end }
        func fractionAt(_ travel: CGFloat) -> CGFloat { rightward ? travel : 1-travel }
    }

    private static let flockInterval: CGFloat=12
    static let leavesPerFlock=14
    static let leadLeafDuration: CGFloat=5.15
    private static func flightGroup(_ group: Int) -> [Flight] {
        guard group>=0 else { return [] }
        let start=CGFloat(group)*flockInterval
        let rightward=direction(at:start)>0
        return (0..<leavesPerFlock).map { i in
            let j=CGFloat(i)
            let lands=[1,3,6,8,10,12].contains(i)
            let base: [CGFloat]=[1,0.29,1,0.43,1,1,0.61,1,0.72,1,0.20,1,0.81,1]
            let offset=0.052*sin(CGFloat(group)*2.11+j*1.81)
            let end=lands ? min(0.86,max(0.14,base[i]+offset)) : 1
            let delay=i<10 ? 0.92+j*0.36 : 2.45+(j-10)*0.35
            return Flight(id:group*leavesPerFlock+i,start:start+delay,duration:leadLeafDuration+j*0.11,
                          rightward:rightward,end:end,landing:lands,
                          height:24+(j*11).truncatingRemainder(dividingBy:48),
                          scale:0.76+(j*0.14).truncatingRemainder(dividingBy:0.43),
                          tint:(i+group)%3,tilt:22*sin(CGFloat(group)*0.83+j*2.32))
        }
    }

    static func leaves(at time: CGFloat,width: CGFloat,ground: CGFloat,
                       snowHeight: (CGFloat)->CGFloat = {_ in 0}) -> [Leaf] {
        guard time>=0 else { return [] }
        return flightGroup(Int(time/flockInterval)).compactMap { flight in
            let travel=(time-flight.start)/flight.duration
            guard travel>=0,travel<flight.end else { return nil }
            let fraction=flight.fractionAt(travel),k=travel/flight.end
            let wave=(1+sin(time*5.0+CGFloat(flight.id%leavesPerFlock)*1.4))/2
            let loft=flight.height+sin(travel*8.0+CGFloat(flight.id%leavesPerFlock))*6.5
            let y=ground+(flight.landing
                ? (loft*(1-pow(k,1.85))+(snowHeight(fraction)+1.1)*pow(k,1.85))
                : loft+5*sin(travel*6))
            let angle=flight.landing ? (flight.tilt+sin(time*5.0)*38*(1-k))
                                     : (flight.rightward ? -32 : 32)+sin(time*5.0+CGFloat(flight.id))*44
            let opacity=flight.landing ? min(1,0.17+k*6) : min(0.94,sin(.pi*travel)*2.8)
            return Leaf(position:CGPoint(x:fraction*width,y:y),angle:angle,
                        scale:flight.scale*(0.83+wave*0.17),opacity:opacity,tint:flight.tint)
        }
    }

    static func landings(after previous: CGFloat,through time: CGFloat) -> [GroundLeaf] {
        guard time>previous,time>=0 else { return [] }
        let start=max(0,previous)
        return (Int(start/flockInterval)...Int(time/flockInterval)).flatMap(flightGroup).compactMap { flight in
            guard flight.landing,flight.landedAt>previous,flight.landedAt<=time else { return nil }
            return GroundLeaf(id:flight.id,fraction:flight.fractionAt(flight.end),tilt:flight.tilt,
                              scale:flight.scale,tint:flight.tint)
        }
    }
}

struct DockLeafLitter {
    private(set) var fallen: [DockWeather.GroundLeaf]=[]
    private(set) var cargo: [DockWeather.GroundLeaf]=[]

    mutating func add(_ leaves: [DockWeather.GroundLeaf]) {
        for leaf in leaves where fallen.count<48 && !fallen.contains(where:{$0.id==leaf.id}) {
            fallen.append(leaf)
        }
    }

    mutating func scoop(from: CGFloat,to: CGFloat,reach: CGFloat) {
        let low=min(from,to)-reach,high=max(from,to)+reach
        cargo.append(contentsOf:fallen.filter{ (low...high).contains($0.fraction) })
        fallen.removeAll { (low...high).contains($0.fraction) }
    }

    /// Transfer one nearby leaf to Sandy, leaving the plow cargo untouched.
    mutating func vacuum(near fraction: CGFloat, reach: CGFloat) -> DockWeather.GroundLeaf? {
        guard reach>=0, let i=fallen.indices.min(by:{abs(fallen[$0].fraction-fraction)<abs(fallen[$1].fraction-fraction)}),
              abs(fallen[i].fraction-fraction)<=reach else { return nil }
        return fallen.remove(at:i)
    }

    mutating func finishPass() { cargo.removeAll(keepingCapacity:true) }
}
