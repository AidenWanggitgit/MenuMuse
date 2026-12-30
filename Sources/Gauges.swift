import SwiftUI

enum GaugeTone {
    case standard, caution, critical, success
    func color(_ base: Color, onLight: Bool) -> Color {
        switch self {
        case .standard: return base
        case .caution: return Color(rgb:onLight ? 0x995100 : 0xFFCA66)
        case .critical: return Color(rgb:onLight ? 0xB2172A : 0xFF7577)
        case .success: return Color(rgb:onLight ? 0x00794A : 0x66EBAC)
        }
    }
}

struct BatteryStatus {
    enum Mode:String {
        case unknown="暂无电池信息", battery="电池供电", charging="充电中", connected="已接电源", full="已充满"
    }
    let level:Int?
    let mode:Mode
    init(_ metrics: MetricsReading) {
        level=metrics.batteryPercent.map{min(100,max(0,$0))}
        if metrics.charging == true {mode = .charging}
        else if metrics.pluggedIn == true {mode = metrics.isCharged == true || level == 100 ? .full : .connected}
        else {mode = level == nil ? .unknown : .battery}
    }
    var fraction:Double {Double(level ?? 0)/100}
    var text:String {level.map{"\($0)%"} ?? "—"}
    var tone:GaugeTone {
        if mode == .charging {return .success}
        if mode == .full {return .standard}
        guard let level else{return .standard}
        if level <= 10 {return .critical}
        return level <= 20 ? .caution : .standard
    }
    var description:String {text+" · "+mode.rawValue}
}

extension FocusClock {
    var tone:GaugeTone {
        if state == .done {return .success}
        if fraction <= 0.1 {return .critical}
        return fraction <= 0.2 ? .caution : .standard
    }
    var description:String {state.rawValue+" · "+display+" / \(total/60) 分钟"}
}

/// The same artwork is used at native size, in the inspector and in the enlarged preview.
struct TrayGlyph:View {
    let style:IconStyle
    var zoom:CGFloat=1
    var body:some View {
        VStack(spacing:2*zoom){
            ForEach(0..<2,id:\.self){row in
                HStack(spacing:2*zoom){
                    ForEach(0..<2,id:\.self){column in
                        ZStack{
                            if style == .classic {
                                RoundedRectangle(cornerRadius:1.25*zoom,style:.continuous).fill()
                            } else if row == 0 && column == 1 {
                                Circle().fill()
                            } else {
                                RoundedRectangle(cornerRadius:1.65*zoom,style:.continuous)
                                    .strokeBorder(lineWidth:1.25*zoom)
                            }
                        }.frame(width:5*zoom,height:5*zoom)
                    }
                }
            }
        }.fixedSize().accessibilityLabel("收纳应用")
    }
}

struct MoodGlyph:View {
    let name:String
    let style:IconStyle
    let size:CGFloat
    var body:some View{
        Image(systemName:style.symbol(name))
            .resizable().aspectRatio(contentMode:.fit)
            .symbolRenderingMode(.monochrome)
            .font(.system(size:size,weight:style == .outline ? .semibold : .medium))
            .frame(width:size*1.18,height:size)
            .accessibilityLabel(moodTitle(name))
    }
}

struct BatteryGauge:View {
    let status:BatteryStatus
    var ink:Color = .primary
    var light:Bool? = nil
    var zoom:CGFloat = 1
    var style:IconStyle = .outline
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        let onLight=light ?? (scheme == .light)
        let color=status.tone.color(ink,onLight:onLight)
        let outline=style == .outline
        let inset:CGFloat=outline ? 2 : 0
        let bodyShape=RoundedRectangle(cornerRadius:3*zoom,style:.continuous)
        HStack(spacing:0.85*zoom) {
            ZStack(alignment:.leading){
                if outline {
                    bodyShape.strokeBorder(color,lineWidth:1.15*zoom)
                } else {
                    bodyShape.fill(color.opacity(0.24))
                }
                RoundedRectangle(cornerRadius:(outline ? 1 : 3)*zoom,style:.continuous)
                    .fill(color)
                    .frame(width:(16-2*inset)*zoom,height:(10-2*inset)*zoom)
                    .mask(alignment:.leading) {
                        Rectangle().frame(width:(16-2*inset)*CGFloat(status.fraction)*zoom)
                    }
                    .padding(inset*zoom)
            }
            .frame(width:16*zoom,height:10*zoom)
            .overlay{
                if status.mode == .charging {
                    // A transparent moat, so the bolt stays legible on either side of the fill.
                    Image(systemName:"bolt.fill").font(.system(size:7.5*zoom,weight:.bold))
                        .scaleEffect(x:1.55,y:1.35).blendMode(.destinationOut)
                }
            }.compositingGroup()
            .overlay{
                if status.mode == .charging{
                    Image(systemName:"bolt.fill").font(.system(size:7.5*zoom,weight:.bold))
                        .foregroundStyle(color)
                }
            }
            Capsule().fill(status.mode == .connected ? GaugeTone.success.color(ink,onLight:onLight) : color)
                .frame(width:1.25*zoom,height:4*zoom)
        }.fixedSize()
        .accessibilityElement(children:.ignore).accessibilityLabel("电量 "+status.description)
    }
}

struct FocusGauge:View {
    let clock:FocusClock
    var ink:Color = .primary
    var light:Bool? = nil
    var zoom:CGFloat = 1
    var style:IconStyle = .outline
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        let color=clock.tone.color(ink,onLight:light ?? (scheme == .light))
        let thin=style == .outline
        let line:CGFloat=(thin ? 1.4 : 2.1)*zoom
        let remaining=CGFloat(clock.fraction)
        let diameter=(thin ? 11 : 10.5)*zoom
        ZStack {
            Circle().stroke(color.opacity(clock.state == .done ? 1 : 0.25),lineWidth:line)
            if clock.left>0 {
                Circle().trim(from:0,to:remaining)
                    .stroke(color,style:StrokeStyle(lineWidth:line,lineCap:.round))
                    .rotationEffect(.degrees(-90))
            }
            switch clock.state {
            case .idle:
                if thin {
                    Path { p in
                        let c=diameter/2
                        p.move(to:CGPoint(x:c,y:c-2.8*zoom))
                        p.addLine(to:CGPoint(x:c,y:c))
                        p.addLine(to:CGPoint(x:c+2*zoom,y:c+1.1*zoom))
                    }.stroke(color,style:StrokeStyle(lineWidth:1.3*zoom,lineCap:.round,lineJoin:.round))
                }
            case .running:
                if thin {
                    Circle().fill(color).frame(width:2.85*zoom,height:2.85*zoom)
                        .offset(y:-diameter/2).rotationEffect(.degrees(360*clock.fraction))
                } else {
                    Circle().fill(color).frame(width:3*zoom,height:3*zoom)
                }
            case .paused:
                HStack(spacing:1.5*zoom){
                    Capsule().fill(color).frame(width:1.5*zoom,height:4.6*zoom)
                    Capsule().fill(color).frame(width:1.5*zoom,height:4.6*zoom)
                }
            case .done:
                Image(systemName:"checkmark").font(.system(size:6*zoom,weight:.heavy)).foregroundStyle(color)
            }
        }.frame(width:diameter,height:diameter)
        .frame(width:12*zoom,height:13*zoom)
        .accessibilityElement(children:.ignore).accessibilityLabel(clock.description)
    }
}