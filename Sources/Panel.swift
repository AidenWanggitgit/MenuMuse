import SwiftUI
import AppKit

struct QuickPanel:View {
    @ObservedObject var studio: Studio
    @State var selectedDay=Date()
    var choices:some View{
        Menu {
            Button("图标收纳…"){studio.openEditor(.icons)}
            Button("切换表盘"){studio.page = .faces}
            Button("实时状态"){studio.page = .metrics}
            Button("专注钟"){studio.page = .focus}
            if studio.current.parts.contains(.mood){Button("更换心情图案"){studio.page = .mood}}
            Button("日历与计数器"){studio.page = .extra}
            Divider()
            Button("菜单栏设置…"){studio.openEditor(.settings)}
            Button("退出 MenuMuse"){NSApp.terminate(nil)}
        } label: {Image(systemName:"ellipsis.circle").font(.system(size:15))}
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多")
    }
    var faces: some View {
        ScrollView(showsIndicators:false){
            VStack(spacing:6){
                ForEach(studio.prefs.faces){f in
                    Button {
                        if let i=studio.prefs.faces.firstIndex(where:{$0.id==f.id}){studio.choose(i)}
                    }label:{
                        HStack{
                            Text(f.label).fontWeight(.medium).lineLimit(1)
                            Spacer(minLength:5)
                            let size=FaceLayout(face:f,data:studio.readout).total
                            FaceView(face:f,data:studio.readout,zoom:min(1,175/size))
                            Image(systemName:"checkmark").fontWeight(.semibold)
                                .opacity(studio.current.id == f.id ? 1:0)
                        }.frame(height:42).padding(.horizontal,12)
                    }.buttonStyle(PickTile(selected:studio.current.id==f.id))
                }
            }
        }.frame(height:min(CGFloat(studio.prefs.faces.count*48),240))
    }
    private func stat(_ sym:String, _ label:String, _ value:String) -> some View {
        HStack(spacing:9){
            Image(systemName:sym).frame(width:17).foregroundStyle(.secondary)
            Text(label)
            Spacer()
            Text(value).monospacedDigit().fontWeight(.medium)
        }
    }
    var metrics:some View{
        let m=studio.readout.metrics
        return VStack(spacing:11){
            stat("cpu","CPU",Reading.percent(m.cpuPercent))
            stat("memorychip","内存使用估算",Reading.percent(m.memoryPercent))
            let status=BatteryStatus(m)
            HStack(spacing:9){
                BatteryGauge(status:status,style:studio.current.icons)
                Text("电量")
                Spacer()
                Text(status.description).monospacedDigit().fontWeight(.medium)
            }
            Divider()
            stat("arrow.down.left","下载",Reading.rate(m.downBytesPerSecond))
            stat("arrow.up.right","上传",Reading.rate(m.upBytesPerSecond))
        }.padding(5)
    }
    var focus:some View{
        let clock=studio.readout.clock
        return VStack(spacing:12){
            HStack(spacing:16){
                FocusGauge(clock:clock,ink:.accentColor,zoom:3.3,style:studio.current.icons)
                Text(clock.display).font(.system(size:42,weight:.medium,design:.rounded)).monospacedDigit()
            }
            HStack {
                Text(clock.state.rawValue).fontWeight(.medium)
                Spacer()
                Stepper("总时长 \(studio.prefs.minutes) 分钟",value:Binding(get:{studio.prefs.minutes},set:studio.setDuration),in:1...120)
                    .fixedSize().help("保留已专注的时间")
            }
            HStack(spacing:6){ForEach([5,15,25,45,60],id:\.self){minutes in
                Button("\(minutes) 分"){studio.setDuration(minutes)}.controlSize(.small)
            }}
            if clock.running || clock.state == .paused {
                Text("调整总时长会保留已专注的时间").font(.caption).foregroundStyle(.secondary)
            }
            HStack{
                Button(clock.actionTitle){studio.switchTimer()}.buttonStyle(.borderedProminent)
                Button("重置"){studio.resetTimer()}
            }
        }.frame(maxWidth:.infinity).padding(5)
    }
    var extra:some View{
        VStack(spacing:10){
            HStack{
                Text("计数器")
                Spacer()
                Button{studio.setCount(studio.prefs.count-1)}label:{Image(systemName:"minus")}.disabled(studio.prefs.count==0)
                Text("\(studio.prefs.count)").font(.headline).monospacedDigit().frame(minWidth:38)
                Button{studio.setCount(studio.prefs.count+1)}label:{Image(systemName:"plus")}.disabled(studio.prefs.count>=9999)
                Button("清零"){studio.setCount(0)}
            }
            Divider()
            DatePicker("日历",selection:$selectedDay,displayedComponents:.date)
                .datePickerStyle(.graphical).labelsHidden()
        }
    }
    var body:some View{
        VStack(spacing:12){
            if studio.page != .tray {
                HStack {
                    Button{studio.page = .tray}label:{Label("收纳应用",systemImage:"chevron.left")}.buttonStyle(.link)
                    Spacer()
                    Text(studio.page.rawValue).foregroundStyle(.secondary)
                }
            }
            Group{
                switch studio.page {
                case .faces:faces
                case .tray:ToolTrayView()
                case .metrics:metrics
                case .focus:focus
                case .mood:MoodPicker(studio:studio)
                case .extra:extra
                }
            }.frame(maxWidth:.infinity)
            Divider()
            HStack(spacing:12){
                Button{studio.openEditor(.faces)}label:{Label("编辑表盘",systemImage:"slider.horizontal.3")}
                if !studio.prefs.allowsFold || !studio.current.parts.contains(.focus){
                    Button("图标收纳"){studio.openEditor(.icons)}
                }
                Spacer()
                if studio.prefs.allowsFold{
                    Button(studio.collapsed ? "展开图标":"收起图标"){studio.setFold(!studio.collapsed)}
                }
                if studio.current.parts.contains(.focus){
                    Button(studio.readout.clock.actionTitle){studio.switchTimer()}
                }
                choices
            }.buttonStyle(.borderless)
        }.padding(15).frame(width:348)
        .fixedSize(horizontal:false,vertical:true)
        .environment(\.locale,Locale(identifier:"zh_CN"))
    }
}
