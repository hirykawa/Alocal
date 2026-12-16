import AppKit
let root=URL(fileURLWithPath:".build/Alocal.iconset")
try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
    for factor in [1,2] {
        let p=n*factor
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:p,pixelsHigh:p,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(p)/1024,y:CGFloat(p)/1024)
        let tile=NSBezierPath(roundedRect:NSRect(x:86,y:86,width:852,height:852),xRadius:198,yRadius:198)
        NSGradient(starting:NSColor(srgbRed:0.015,green:0.18,blue:0.22,alpha:1),ending:NSColor(srgbRed:0.06,green:0.58,blue:0.52,alpha:1))!.draw(in:tile,angle:70)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineJoin(.round);ctx.setLineCap(.round);ctx.setLineWidth(93)
        ctx.move(to:CGPoint(x:274,y:293));ctx.addLine(to:CGPoint(x:505,y:752));ctx.addLine(to:CGPoint(x:744,y:293));ctx.strokePath()
        ctx.setFillColor(NSColor(srgbRed:0.62,green:1,blue:0.77,alpha:1).cgColor)
        ctx.fillEllipse(in:CGRect(x:442,y:316,width:136,height:136))
        NSGraphicsContext.current=nil
        try rep.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("icon_\(n)x\(n)"+(factor==2 ? "@2x":"")+".png"))
    }
}
