import AppKit

let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let width = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width, bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let c = NSGraphicsContext(bitmapImageRep:image)!
        NSGraphicsContext.current = c
        c.cgContext.scaleBy(x:CGFloat(width)/1024,y:CGFloat(width)/1024)
        let rect = NSRect(x:98,y:98,width:828,height:828)
        let box = NSBezierPath(roundedRect:rect,xRadius:190,yRadius:190)
        let grad=NSGradient(colors:[NSColor(srgbRed:0.42,green:0.72,blue:1,alpha:1),NSColor(srgbRed:0.28,green:0.42,blue:0.94,alpha:1),NSColor(srgbRed:0.24,green:0.21,blue:0.76,alpha:1)])!
        grad.draw(in:box,angle:-63)
        NSColor.white.withAlphaComponent(0.32).setStroke(); box.lineWidth=6;box.stroke()
        NSColor.white.setFill()
        let bell = NSBezierPath()
        bell.move(to:NSPoint(x:300,y:388))
        bell.curve(to:NSPoint(x:351,y:595),controlPoint1:NSPoint(x:345,y:442),controlPoint2:NSPoint(x:344,y:481))
        bell.curve(to:NSPoint(x:468,y:736),controlPoint1:NSPoint(x:355,y:668),controlPoint2:NSPoint(x:407,y:721))
        bell.curve(to:NSPoint(x:556,y:736),controlPoint1:NSPoint(x:470,y:797),controlPoint2:NSPoint(x:554,y:797))
        bell.curve(to:NSPoint(x:673,y:595),controlPoint1:NSPoint(x:617,y:721),controlPoint2:NSPoint(x:669,y:668))
        bell.curve(to:NSPoint(x:724,y:388),controlPoint1:NSPoint(x:680,y:481),controlPoint2:NSPoint(x:679,y:442))
        bell.curve(to:NSPoint(x:698,y:337),controlPoint1:NSPoint(x:739,y:365),controlPoint2:NSPoint(x:730,y:337))
        bell.line(to:NSPoint(x:326,y:337))
        bell.curve(to:NSPoint(x:300,y:388),controlPoint1:NSPoint(x:294,y:337),controlPoint2:NSPoint(x:285,y:365))
        bell.close();bell.fill()
        let clapper=NSBezierPath()
        clapper.move(to:NSPoint(x:445,y:301))
        clapper.curve(to:NSPoint(x:579,y:301),controlPoint1:NSPoint(x:457,y:225),controlPoint2:NSPoint(x:567,y:225))
        clapper.fill()
        NSColor.white.withAlphaComponent(0.85).setStroke()
        for x in [1.0,-1.0] {
            let arc=NSBezierPath()
            arc.move(to:NSPoint(x:512+193*x,y:743))
            arc.curve(to:NSPoint(x:512+255*x,y:610),controlPoint1:NSPoint(x:512+233*x,y:704),controlPoint2:NSPoint(x:512+251*x,y:663))
            arc.lineCapStyle = .round; arc.lineWidth=36;arc.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        try image.representation(using:.png,properties:[:])!.write(to:iconset.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    }
}
