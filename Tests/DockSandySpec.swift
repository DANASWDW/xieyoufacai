import CoreGraphics

@main enum DockSandySpec {
    static func main() {
        var allDirections=Set<Bool>()
        for width:CGFloat in [220,590,1100,1700] {
            let home=width*0.78
            let route=DockSandyRoute(width:width,home:home,seed:17)
            var day: CGFloat=0
            var cycle=0
            while day<86_400 {
                let leftFirst=route.startsLeft(cycle)
                allDirections.insert(leftFirst)
                let first=leftFirst ? route.left : route.right
                let second=leftFirst ? route.right : route.left
                let flip=12.15+abs(home-first)/DockSandyRoute.walkingSpeed
                let liftOff=flip+(route.right-route.left)/DockSandyRoute.walkingSpeed
                func at(_ elapsed: CGFloat) -> DockSandyRoute.Pose { route.pose(cycle:cycle,elapsed:elapsed) }
                precondition(at(9.999).phase == .hover && at(9.999).x == home)
                precondition(at(10).phase == .descend && at(11).lift<1 && at(11).lift>0)
                precondition(at(12.2).phase == .firstWalk && at(12.2).lift==0)
                precondition(abs(at(flip+0.001).x-first)<0.03)
                precondition(abs(at(liftOff-0.001).x-second)<0.03)
                precondition(at(flip+0.1).facing == -at(12.2).facing)
                precondition(at(liftOff+1).phase == .returnHome && at(liftOff+1).lift>0)
                precondition(abs(at(route.duration(cycle)).x-home)<0.001)
                precondition(abs(at(route.duration(cycle)).lift-1)<0.001)
                day+=route.duration(cycle)
                cycle+=1
            }
        }
        precondition(allDirections.count==2)
        precondition(DockSandyRoute.flightTime < DockSandyRoute.pickupGap)
        precondition(DockSandyRoute.ambientLifetime < 2*DockSandyRoute.ambientInterval)
        let trials=DockWeather.landings(after:0,through:11.99)
        precondition(DockWeather.leavesPerFlock==14 && trials.count==6)
        var litter=DockLeafLitter()
        litter.add(trials)
        precondition(litter.vacuum(near:0,reach:0.1)==nil)
        let leaf=trials[2]
        precondition(litter.vacuum(near:leaf.fraction,reach:0)==leaf)
        precondition(litter.vacuum(near:leaf.fraction,reach:0)==nil && litter.fallen.count==5 && litter.cargo.isEmpty)
        litter.scoop(from:0,to:1,reach:0)
        precondition(litter.cargo.count==5 && litter.fallen.isEmpty)
        print("Sandy: 24 simulated hours, both route orders, 10-second hover, leaf transfer and one-at-a-time intake passed.")
    }
}
