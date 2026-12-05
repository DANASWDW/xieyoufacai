import CoreGraphics
import Foundation

/// Stable, geometry-only window decoration. No window title, app contents or
/// random re-rolls while repainting. CGWindowID varies the layout per window.
enum WindowSnowmen {
    struct Figure: Equatable {
        let x: CGFloat
        let width: CGFloat
        let height: CGFloat
        let group: Int
        let tint: Int
    }

    static func figures(id: UInt32, top: CGFloat, spans: [ClosedRange<CGFloat>],
                        canvasHeight: CGFloat, blockers: [CGRect] = []) -> [Figure] {
        // Reserve about a title-bar height only when the roof touches the screen
        // edge; keep window contents and the system menu bar clear.
        let clearHeight = max(0, canvasHeight-top)
        let heightLimit = min(51,max(17,clearHeight-4))
        var intervals=spans
        for block in blockers where block.minY<top+min(16,clearHeight) && block.maxY>top-14 {
            intervals=intervals.flatMap { span in
                let a=block.minX-2, b=block.maxX+2
                if b<=span.lowerBound || a>=span.upperBound { return [span] }
                var remaining:[ClosedRange<CGFloat>]=[]
                if a>span.lowerBound { remaining.append(span.lowerBound...a) }
                if b<span.upperBound { remaining.append(b...span.upperBound) }
                return remaining
            }
        }
        guard let span=intervals.max(by:{ $0.upperBound-$0.lowerBound<$1.upperBound-$1.lowerBound }) else { return [] }
        let width=span.upperBound-span.lowerBound
        guard width>=16 else { return [] }

        var seed=UInt64(id)+0x9e3779b97f4a7c15
        func next(_ limit: Int) -> Int {
            seed = (seed ^ (seed>>30)) &* 0xbf58476d1ce4e5b9
            seed = (seed ^ (seed>>27)) &* 0x94d049bb133111eb
            seed ^= seed>>31
            return Int(seed % UInt64(limit))
        }
        let count=3+next(4)
        // Some windows are all singles; others have one or two asymmetrical pairs.
        let pairs=min(count/2,next(3))
        var groups=Array(repeating:2,count:pairs)+Array(repeating:1,count:count-2*pairs)
        if groups.count>1 {
            for i in stride(from:groups.count-1,through:1,by:-1) {
                groups.swapAt(i,next(i+1))
            }
        }
        let pad=min(width*0.07,11)
        let usable=width-pad*2
        let designs=groups.map { n -> [(CGFloat,Int)] in
            let high=CGFloat(85+next(16))/100
            if n==1 { return [(CGFloat(56+next(44))/100,next(4))] }
            let low=CGFloat(43+next(22))/100
            let items=[(high,next(4)),(low,next(4))]
            return next(2)==0 ? items : Array(items.reversed())
        }
        let widths=designs.map { $0.reduce(CGFloat.zero) { $0+$1.0*0.73 } }
        let pairsLength=CGFloat(pairs)*0.039
        let total=widths.reduce(0,+)+pairsLength
        let h=min(heightLimit,usable/(total+CGFloat(max(0,groups.count-1))*0.25))
        let packed=total*h
        let space=max(0,usable-packed)
        let split=CGFloat(next(52)+24)/100
        let between=groups.count>1 ? space*(0.60+0.27*split)/CGFloat(groups.count-1) : 0
        var x=span.lowerBound+pad+(space-between*CGFloat(max(0,groups.count-1)))*split
        var figures:[Figure]=[]
        for (group,models) in designs.enumerated() {
            for (i,model) in models.enumerated() {
                let height=model.0*h, figureWidth=height*0.73
                if i>0 { x+=h*0.039 }
                figures.append(.init(x:x+figureWidth*0.5,width:figureWidth,height:height,group:group,tint:model.1))
                x+=figureWidth
            }
            x+=between
        }
        return figures
    }

    static func feet(for figure: Figure, nominal: CGFloat, ledge: CGFloat,
                     canvasHeight: CGFloat, blockers: [CGRect]) -> CGFloat? {
        let foot=min(nominal,canvasHeight-figure.height-1)
        guard foot>=max(0,ledge-22) else { return nil }
        let bounds=CGRect(x:figure.x-figure.width*0.5,y:foot,
                          width:figure.width,height:figure.height)
        return blockers.contains(where:{ $0.intersects(bounds) }) ? nil : foot
    }
}
