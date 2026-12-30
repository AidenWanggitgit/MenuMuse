import SwiftUI
import AppKit

/// The same measurements drive the preview, the status image and the click targets.
struct FaceLayout {
    let face: Face
    let data: Reading
    var visible: [Int] {face.parts.indices.filter{face.parts[$0] != .empty}}
    var integrated:Bool {face.style == .blocks && face.narrow}
    var gap: CGFloat {face.clearBackground ? (face.narrow ? 1 : 2) : face.style == .blocks && !face.narrow ? 3 : 0}
    var padding: CGFloat {face.clearBackground ? 0 : integrated ? 1 : face.style == .blocks ? 0 : 3}
    var height:CGFloat {face.narrow ? 19 : 21}
    func width(_ i: Int) -> CGFloat {
        let p=face.parts[i]
        let extra:CGFloat = face.narrow ? 0 : 4
        switch p {
        case .signature:
            let font=NSFont.monospacedSystemFont(ofSize:11.5,weight:.medium)
            let text=data.value(p,face) as NSString
            return max(26,min(98,ceil(text.size(withAttributes:[.font:font]).width)+10))+extra
        case .network: return 54+extra
        case .cpu, .memory, .battery:return face.narrow ? 52 : 58
        case .time, .day:return face.narrow ? 36 : 44
        case .focus:return (data.clock.total>=6000 ? 65 : 58)+(face.narrow ? -3 : 4)
        case .counter: return 51+extra
        case .mood,.tray:return face.narrow ? 20 : 27
        case .empty:return 0
        }
    }
    var total: CGFloat {visible.map(width).reduce(2*padding,+) + gap*CGFloat(max(0,visible.count-1))}
    func at(x: CGFloat) -> Int {
        var x0=padding
        for i in visible {
            if x < x0+width(i)+gap/2{return i}
            x0 += width(i)+gap
        }
        return visible.last ?? 1
    }
    var fingerprint: String {
        visible.map { i -> String in
            switch face.parts[i] {
            case .focus:return data.clock.description
            case .battery:return BatteryStatus(data.metrics).description
            default:return data.value(face.parts[i],face)
            }
        }.joined(separator:"/")
    }
}

struct FaceView: View {
    let face:Face
    let data:Reading
    var zoom:CGFloat=1
    var l:FaceLayout {FaceLayout(face:face,data:data)}
    var lightPlate:Bool {ThemeHex.isDark(face.tint)}
    var plate:Color {Color(rgb:lightPlate ? 0xFBFCFE : 0x0B1019)}
    var neutral:Color {lightPlate ? Color(rgb:0x101520) : .white}
    func lightAt(_ i:Int)->Bool {!face.clearBackground && face.style == .blocks && !face.narrow && i == 1 ? !lightPlate : lightPlate}
    func colorAt(_ i:Int)->Color{
        if face.clearBackground && face.style == .blocks {
            return i == 1 || !l.visible.contains(1) ? face.accent : neutral
        }
        if l.integrated{return i == 0 && l.visible.count>1 ? neutral : face.accent}
        if face.style == .blocks && i == 1{return face.accent.onColor}
        if face.style == .orbit && i == 1 && l.visible.count>1{return neutral}
        if face.style == .airy && i != 1 && l.visible.contains(1){return neutral}
        return face.accent
    }
    @ViewBuilder func mark(_ part:Part,_ i:Int)->some View {
        switch part {
        case .focus:
            FocusGauge(clock:data.clock,ink:colorAt(i),light:lightAt(i),zoom:zoom,style:face.icons)
        case .battery:
            BatteryGauge(status:BatteryStatus(data.metrics),ink:colorAt(i),light:lightAt(i),zoom:zoom,style:face.icons)
        case .tray:
            TrayGlyph(style:face.icons,zoom:zoom)
        case .mood:
            MoodGlyph(name:face.mood,style:face.icons,size:(face.narrow ? 12 : 13)*zoom)
        case .signature,.day,.time,.empty: EmptyView()
        default:
            Image(systemName:part.icon).font(.system(size:10.5*zoom,weight:.semibold))
                .imageScale(.medium)
                .symbolRenderingMode(.monochrome)
                .lineLimit(1).minimumScaleFactor(0.65)
        }
    }
    @ViewBuilder func element(_ i:Int)->some View {
        let part=face.parts[i], text=data.value(part,face)
        HStack(spacing:(face.narrow ? 2 : 3)*zoom){
            mark(part,i)
            if !text.isEmpty {
                Text(verbatim:text).font(.system(size:(face.narrow ? 11 : 11.5)*zoom,weight:face.narrow ? .medium : .semibold,design:face.font.design))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
            }
        }.foregroundStyle(colorAt(i))
        .padding(.horizontal,(face.narrow ? 1 : 2)*zoom)
        .frame(width:l.width(i)*zoom,height:l.height*zoom)
        .shadow(color:face.clearBackground ? (lightPlate ? Color.white : Color.black).opacity(0.52) : .clear,
                radius:0.8*zoom,y:0.45*zoom)
        .background{
            if face.clearBackground {
                EmptyView()
            } else if l.integrated && i == 1 && l.visible.count>1 {
                RoundedRectangle(cornerRadius:CGFloat(max(0,face.radius-1))*zoom,style:.continuous)
                    .fill(face.accent.opacity(0.14)).padding(.vertical,1.5*zoom)
            } else if face.style == .blocks && !face.narrow {
                RoundedRectangle(cornerRadius:CGFloat(face.radius)*zoom,style:.continuous)
                    .fill((i==1 ? face.accent : plate).opacity(i==1 ? 1 : face.alpha))
            }
        }.overlay(alignment:.leading){
            if !face.clearBackground && face.style == .orbit && l.visible.first != i {
                Rectangle().fill(neutral.opacity(0.22)).frame(width:0.6*zoom,height:10*zoom)
            }
        }
    }
    var body:some View {
        HStack(spacing:l.gap*zoom){
            ForEach(l.visible,id:\.self){i in element(i)}
        }
        .padding(.horizontal,l.padding*zoom)
        .frame(width:l.total*zoom,height:l.height*zoom)
        .background{
            if !face.clearBackground && (face.style != .blocks || l.integrated) {
                RoundedRectangle(cornerRadius:CGFloat(face.radius)*zoom,style:.continuous)
                    .fill(plate.opacity(face.style == .airy ? face.alpha*0.78 : face.alpha))
                    .overlay(RoundedRectangle(cornerRadius:CGFloat(face.radius)*zoom,style:.continuous)
                        .strokeBorder(.white.opacity(face.style == .airy ? 0.35 : 0.12),lineWidth:0.6*zoom))
            }
        }
        .frame(height:21*zoom)
    }
}
struct Silkscreen: View {
    let style: Style
    var shades: [Color] {
        switch style {
        case .orbit: return [0x1C3459,0x38637E,0x589B9C,0xAEC8B3].map{Color(rgb:$0)}
        case .blocks:return [0x162246,0x314982,0x6288DE,0x98D9EB].map{Color(rgb:$0)}
        case .airy:return [0x56395A,0xA85F79,0xEB927C,0xFFDBAD].map{Color(rgb:$0)}
        }
    }
    var body:some View {
        Canvas{ctx,size in
            let w=size.width,h=size.height
            let base=Path(CGRect(origin:.zero,size:size))
            ctx.fill(base,with:.linearGradient(Gradient(colors:shades),startPoint:.zero,endPoint:CGPoint(x:w*0.93,y:h*1.28)))
            for j in 0..<4 {
                let f=CGFloat(j)/3
                var p=Path()
                p.move(to:CGPoint(x:-2,y:h*(0.34+f*0.65)))
                p.addCurve(to:CGPoint(x:w+1,y:h*(0.02+0.86*f)),control1:CGPoint(x:w*0.44,y:h*(1.55-0.32*f)),control2:CGPoint(x:w*0.64,y:h*(-0.54+f)))
                p.addLine(to:CGPoint(x:w+1,y:h+1))
                p.addLine(to:CGPoint(x:-2,y:h+1))
                p.closeSubpath()
                let c=[shades[0].opacity(0.66),shades[1].opacity(0.57),shades[3].opacity(0.66)]
                ctx.fill(p,with:.linearGradient(Gradient(colors:c),startPoint:CGPoint(x:w*0.04,y:h),endPoint:CGPoint(x:w*0.98,y:0)))
                ctx.stroke(p,with:.color(.white.opacity(0.19)),lineWidth:0.65)
            }
        }
    }
}
