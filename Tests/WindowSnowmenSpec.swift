import CoreGraphics

@main enum WindowSnowmenSpec {
    static func main() {
        var counts=Set<Int>()
        var sawPair=false
        var sawSingles=false
        for id in UInt32(1)...400 {
            let people=WindowSnowmen.figures(id:id,top:300,spans:[50...450],canvasHeight:600)
            counts.insert(people.count)
            precondition((3...6).contains(people.count))
            precondition(Set(people.map(\.height)).count>=2)
            precondition(people.allSatisfy { $0.x-$0.width/2>=50 && $0.x+$0.width/2<=450 })
            for (a,b) in zip(people,people.dropFirst()) {
                let gap=b.x-b.width/2-(a.x+a.width/2)
                precondition(gap>=0)
                if a.group==b.group { precondition(a.height != b.height && gap<3);sawPair=true }
            }
            sawSingles = sawSingles || Set(people.map(\.group)).count==people.count
            let shifted=WindowSnowmen.figures(id:id,top:280,spans:[90...490],canvasHeight:600)
            precondition(zip(people,shifted).allSatisfy { abs($1.x-$0.x-40)<0.001 && $0.tint==$1.tint && $0.height==$1.height })
            let tight=WindowSnowmen.figures(id:id,top:394,spans:[4...49],canvasHeight:400)
            precondition(tight.count==people.count)
            precondition(tight.allSatisfy {
                guard let feet=WindowSnowmen.feet(for:$0,nominal:397,ledge:394,canvasHeight:400,blockers:[]) else { return false }
                return feet+$0.height<400
            })
        }
        precondition(counts==Set(3...6) && sawPair && sawSingles)
        let block=CGRect(x:95,y:270,width:259,height:200)
        let partial=WindowSnowmen.figures(id:42,top:300,spans:[0...430],canvasHeight:600,blockers:[block])
        precondition((3...6).contains(partial.count) && partial.allSatisfy {
            WindowSnowmen.feet(for:$0,nominal:303,ledge:300,canvasHeight:600,blockers:[block]) != nil
        })
        let absent=WindowSnowmen.figures(id:42,top:300,spans:[110...300],canvasHeight:600,blockers:[block])
        precondition(absent.isEmpty)
        print("400 window layouts: three to six, mixed sizes, singles and pairs, move stability, clipping, cover avoidance passed.")
    }
}
