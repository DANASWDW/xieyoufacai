import AppKit

@main enum DockRosterSpec {
    static func main() {
        precondition(DockResident.allCases.count==29)
        let roster=DockCommerce.rotatingBuyers
        precondition(roster.count==28 && roster.contains(.gary) && roster.contains(.crab) && !roster.contains(.star))
        for width: CGFloat in [510,1442] {
            let map=DockCommerce.Layout(width:width,shop:width*0.49,mailbox:width*0.20)
            let time=Date(timeIntervalSince1970:1_767_225_600)
            var shop=DockCommerce(seed:8237)
            let step:CGFloat=0.10
            var homeByActor:[DockResident:Int]=[:]
            for i in 0..<44_000 {
                let t=CGFloat(i)*step
                _=shop.step(step,layout:map,date:time.addingTimeInterval(Double(t)),
                            elapsed:t,vehicle:false,avoid:[.star])
                for actor in shop.customers {
                    precondition(homeByActor[actor.actor,default:actor.home]==actor.home)
                    homeByActor[actor.actor]=actor.home
                }
                if shop.returnedActors==roster { break }
            }
            precondition(shop.servedActors==roster && shop.returnedActors==roster,
                         "Unserved: \(roster.subtracting(shop.servedActors)); not home: \(roster.subtracting(shop.returnedActors)); width=\(width)")
        }
        print("All 28 rotating buyers ordered and returned to their doors; Patrick uses his separate tested route.")
    }
}
