import AppKit

guard CommandLine.arguments.count == 2 else { exit(2) }
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let marks: [(CGFloat, CGFloat, CGFloat)] = [
    (238, 706, 9), (765, 656, 10), (726, 796, 8), (828, 489, 6),
    (295, 356, 7), (716, 253, 11), (193, 481, 6), (467, 806, 5)
]
let origin = CGPoint(x:512,y:512)
func point(_ radius: CGFloat,_ degrees: Double) -> CGPoint {
    let a = degrees * .pi / 180
    return CGPoint(x:origin.x+radius*cos(a),y:origin.y+radius*sin(a))
}

func writeIcon(size: Int, name: String) throws {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,
                             hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ns=NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=ns
    let ctx=ns.cgContext
    ctx.clear(CGRect(x:0,y:0,width:size,height:size))
    let scale=CGFloat(size)/1024
    ctx.scaleBy(x:scale,y:scale)
    let tile=NSBezierPath(roundedRect:CGRect(x:68,y:68,width:888,height:888),xRadius:202,yRadius:202)
    NSGradient(starting:NSColor(srgbRed:0.05,green:0.09,blue:0.24,alpha:1),
               ending:NSColor(srgbRed:0.07,green:0.42,blue:0.54,alpha:1))!.draw(in:tile,angle:124)
    NSColor.white.withAlphaComponent(0.16).setStroke(); tile.lineWidth=6;tile.stroke()
    let aurora=NSBezierPath(ovalIn:CGRect(x:154,y:150,width:716,height:716))
    NSGradient(starting:NSColor(srgbRed:0.31,green:0.81,blue:1,alpha:0.27),
               ending:NSColor(srgbRed:0.32,green:0.82,blue:1,alpha:0))!.draw(in:aurora,relativeCenterPosition:.zero)
    for (x,y,r) in marks {
        NSColor(srgbRed:0.79,green:0.96,blue:1,alpha:0.75).setFill()
        NSBezierPath(ovalIn:CGRect(x:x-r,y:y-r,width:2*r,height:2*r)).fill()
    }
    let flake=NSBezierPath()
    for i in 0..<6 {
        let a=Double(90+i*60)
        flake.move(to:origin);flake.line(to:point(275,a))
        for sign in [-1.0,1.0] {
            flake.move(to:point(170,a));flake.line(to:point(223,a+sign*19))
            flake.move(to:point(108,a));flake.line(to:point(145,a+sign*24))
        }
    }
    flake.lineCapStyle = .round; flake.lineJoinStyle = .round
    NSColor(srgbRed:0.34,green:0.87,blue:1,alpha:0.32).setStroke()
    flake.lineWidth=56;flake.stroke()
    NSColor(srgbRed:0.92,green:0.99,blue:1,alpha:1).setStroke()
    flake.lineWidth=33;flake.stroke()
    NSColor.white.setFill()
    NSBezierPath(ovalIn:CGRect(x:491,y:491,width:42,height:42)).fill()
    NSGraphicsContext.restoreGraphicsState()
    guard let bytes=rep.representation(using:.png,properties:[:]) else { throw CocoaError(.fileWriteUnknown) }
    try bytes.write(to:output.appendingPathComponent(name))
}

for n in [16,32,128,256,512] {
    try writeIcon(size:n,name:"icon_\(n)x\(n).png")
    try writeIcon(size:n*2,name:"icon_\(n)x\(n)@2x.png")
}
