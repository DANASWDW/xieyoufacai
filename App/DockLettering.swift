import CoreGraphics

// Original hand-drawn paths. No platform font/layout work in the animation pass.
enum DockLettering {
    typealias Stroke = [(CGFloat, CGFloat)]
    static let restaurant: [Stroke] = [
        [(1,6),(2.3,7.9),(4.2,7.9),(3,6.5)],[(1.2,6.1),(4.5,6.1),(4.5,3.6),(1.2,3.6),(1.2,6.1)],
        [(1.3,4.9),(4.4,4.9)],[(2.8,6),(2.8,3.6)],[(4.9,7.6),(7.7,7.6),(7.4,5.1),(6.6,5.1)],
        [(6,7.6),(5.8,6.2),(5.1,5.3)],[(5.3,4.8),(5,3.7),(7.8,3.7)],[(6.7,4.9),(6.7,3.2)],
        [(2.1,2.9),(7,2.9),(7,0.9),(2.1,0.9),(2.1,2.9)],[(2.2,1.9),(6.9,1.9)],
        [(4.5,3.2),(4.5,0.2),(7.8,0.5)],[(7,1.2),(8,0.1)],
        [(10.6,7.8),(9.2,5.4),(8.7,4.9)],[(9.9,6.5),(9.9,3.7)],
        [(11.2,7.5),(15.6,7.5),(15.6,5.6),(11.2,5.6),(11.2,7.5)],[(10.8,4.9),(16.1,4.9)],
        [(13.5,5.8),(13.5,3.3)],[(13.1,4.8),(11,3.4)],[(13.9,4.8),(15.9,3.4)],
        [(10.2,2.5),(16.5,2.5)],[(13.4,3.2),(13.4,0.5)],[(9.5,0.4),(17,0.4)],
        [(18.5,7),(25.1,7)],[(19.2,4.1),(24.4,4.1)],[(18.2,1),(25.4,1)],[(21.8,7),(21.8,1)]
    ]
    static let currency: [Stroke] = [
        [(2.7,3.8),(1.5,4.7),(-0.8,4.7),(-2.6,3.6),(-2.7,1.7),(-1.5,0.7),(1.7,-0.2),
         (2.7,-1.3),(2.6,-3.2),(1.1,-4.4),(-1.4,-4.4),(-2.9,-3.5)],
        [(0,5.7),(0,-5.2)]
    ]

    static func path(_ strokes: [Stroke], x: CGFloat, y: CGFloat, scale: CGFloat = 1) -> CGPath {
        let result = CGMutablePath()
        for stroke in strokes {
            if let first = stroke.first {
                result.move(to: CGPoint(x: x + scale * first.0, y: y + scale * first.1))
                for point in stroke.dropFirst() {
                    result.addLine(to: CGPoint(x: x + scale * point.0, y: y + scale * point.1))
                }
            }
        }
        return result
    }
    static let restaurantPath = path(restaurant, x: -9.2, y: 30.8, scale: 0.70)
    static let currencyPath = path(currency, x: 0, y: -0.6)
}
