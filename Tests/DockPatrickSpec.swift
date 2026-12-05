import CoreGraphics

@main enum DockPatrickSpec {
    static func main() {
        let memory:CGFloat=360
        let base:CGFloat=43, scale:CGFloat=0.9
        let rockTop=base+scale*39
        let heights=(0...100).map { DockPatrick.hoverFeet(base:base,scale:scale,time:CGFloat($0)*0.07) }
        precondition((heights.min() ?? 0)>rockTop+15)
        precondition((heights.max() ?? 0)-(heights.min() ?? 0)>3)
        var trip=DockPatrick()
        for _ in 0..<21 { trip.step(0.5,distance:memory,roadClear:false) }
        precondition(trip.wantsRoad && !trip.onRoad)
        trip.step(0.05,distance:memory,roadClear:true)
        precondition(trip.phase == .descending && trip.onRoad && !trip.hasBurger)
        var elapsed: CGFloat=0
        func stepTo(_ phase: DockPatrick.Phase, maxSeconds: CGFloat) {
            let until=elapsed+maxSeconds
            while trip.phase != phase && elapsed<until {
                trip.step(0.05,distance:memory,roadClear:true)
                elapsed+=0.05
            }
            precondition(trip.phase == phase)
        }
        stepTo(.outbound,maxSeconds:4)
        stepTo(.buying,maxSeconds:12)
        let counter=trip.pose(home:40,sidewalk:60,shop:420,roof:75,ground:43)
        precondition(counter.x==420 && counter.y==43 && !trip.hasBurger)
        stepTo(.returning,maxSeconds:4)
        precondition(trip.orders==1 && trip.hasBurger && trip.onRoad)
        stepTo(.ascending,maxSeconds:13)
        stepTo(.eating,maxSeconds:4)
        precondition(!trip.onRoad && trip.hasBurger)
        let dining=elapsed
        for _ in 0..<620 { trip.step(0.05,distance:memory,roadClear:false);elapsed+=0.05 }
        precondition(trip.phase == .eating && trip.bites==3)
        let roof=trip.pose(home:40,sidewalk:60,shop:420,roof:75,ground:43)
        precondition(roof.x==40 && roof.y==75)
        stepTo(.spinning,maxSeconds:31)
        precondition(abs(elapsed-dining-60)<0.1 && !trip.hasBurger)
        let rotating=elapsed
        for _ in 0..<290 { trip.step(0.05,distance:memory,roadClear:false);elapsed+=0.05 }
        precondition(trip.turns>2.89 && trip.turns<2.91)
        stepTo(.idle,maxSeconds:1)
        precondition(abs(elapsed-rotating-15)<0.1 && trip.loops==1 && trip.delay==180)
        for _ in 0..<3599 { trip.step(0.05,distance:memory,roadClear:true) }
        precondition(trip.phase == .idle && trip.delay>0)
        trip.step(0.10,distance:memory,roadClear:false)
        precondition(trip.phase == .idle && trip.wantsRoad && trip.orders==1)
        trip.step(0.05,distance:memory,roadClear:true)
        precondition(trip.phase == .descending)
        print("Patrick: safe route, purchase, rooftop meal (60 s), three turns (15 s), rest (180 s), repeat passed.")
    }
}
