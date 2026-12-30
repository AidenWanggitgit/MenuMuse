import AppKit
let path=URL(fileURLWithPath:CommandLine.arguments[1])
let space=CGColorSpaceCreateDeviceRGB()
func rgb(_ v:Int)->CGColor { CGColor(red:CGFloat(v>>16&255)/255,green:CGFloat(v>>8&255)/255,blue:CGFloat(v&255)/255,alpha:1) }
for side in [16,32,128,256,512]{
 for scale in 1...2 {
    let size=side*scale
    let ctx=CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
    func rr(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat)->CGPath {
        CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)
    }
    let shape=rr(92,92,840,840,206)
    ctx.saveGState()
    ctx.setShadow(offset:CGSize(width:0,height:-13),blur:23,color:CGColor(gray:0,alpha:0.24))
    ctx.addPath(shape);ctx.setFillColor(rgb(0x143345));ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(shape);ctx.clip()
    let gradient=CGGradient(colorsSpace:space,colors:[rgb(0x203259),rgb(0x2D81A7),rgb(0x95E5C5)] as CFArray,locations:[0,0.57,1])!
    ctx.drawLinearGradient(gradient,start:CGPoint(x:270,y:20),end:CGPoint(x:670,y:987),options:[.drawsAfterEndLocation,.drawsBeforeStartLocation])
    ctx.saveGState()
    ctx.setShadow(offset:CGSize(width:0,height:-25),blur:40,color:CGColor(gray:0.04,alpha:0.45))
    ctx.setFillColor(rgb(0x101B29));ctx.addPath(rr(161,367,702,295,147));ctx.fillPath()
    ctx.restoreGState()
    ctx.setStrokeColor(CGColor(gray:1,alpha:0.32));ctx.setLineWidth(5);ctx.addPath(rr(161,367,702,295,147));ctx.strokePath()
    ctx.setLineCap(.round);ctx.setLineWidth(40);ctx.setStrokeColor(rgb(0xAFF997))
    ctx.addArc(center:CGPoint(x:327,y:515),radius:71,startAngle:0.5*CGFloat.pi,endAngle:2.22*CGFloat.pi,clockwise:false);ctx.strokePath()
    for (x,h) in [(517,82),(609,158),(701,112)] {
        ctx.addPath(rr(CGFloat(x)-25,CGFloat(515-h/2),50,CGFloat(h),25))
        ctx.setFillColor(rgb(0xF0F8FF));ctx.fillPath()
    }
    let image=NSBitmapImageRep(cgImage:ctx.makeImage()!)
    let name="icon_\(side)x\(side)"+(scale==2 ? "@2x" : "")+".png"
    try image.representation(using:.png,properties:[:])!.write(to:path.appendingPathComponent(name))
 }
}
// Each modern ICNS element carries one independent PNG representation.
let elementTypes=["icp4","ic11","icp5","ic12","ic07","ic13","ic08","ic14","ic09","ic10"]
func wrap(_ type:String,_ body:Data)->Data{
    var size=UInt32(8+body.count).bigEndian
    return Data(type.utf8)+withUnsafeBytes(of:&size){ Data($0) }+body
}
var elements=Data()
for (index,side) in [16,32,128,256,512].enumerated(){
    for variant in 0...1{
        let file="icon_\(side)x\(side)"+(variant==1 ? "@2x":"")+".png"
        elements += wrap(elementTypes[index*2+variant],try Data(contentsOf:path.appendingPathComponent(file)))
    }
}
try wrap("icns",elements).write(to:URL(fileURLWithPath:CommandLine.arguments[2]),options:.atomic)
