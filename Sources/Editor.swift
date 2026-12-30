import SwiftUI
import AppKit

extension View {
    func boxCard(_ radius:CGFloat=12) -> some View {
        self.background(.background.opacity(0.72),in:RoundedRectangle(cornerRadius:radius,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:radius,style:.continuous).strokeBorder(.primary.opacity(0.075)))
    }
}
struct PickTile: ButtonStyle {
    let selected: Bool
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
            .foregroundStyle(selected ? Color.accentColor : .primary)
            .background(RoundedRectangle(cornerRadius:10,style:.continuous)
                .fill(selected ? Color.accentColor.opacity(0.105) : Color.primary.opacity(configuration.isPressed ? 0.12 : hover ? 0.075 : 0.041)))
            .overlay(RoundedRectangle(cornerRadius:10,style:.continuous)
                .strokeBorder(selected ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.025),lineWidth:1.35))
            .onHover{hover=$0}
    }
}

struct CoverView: View {
    @ObservedObject var studio: Studio
    var body: some View {
        let f=studio.current
        ZStack{
            Silkscreen(style:f.style)
            FaceView(face:f,data:studio.readout,zoom:2.1)
                .shadow(color:.black.opacity(0.18),radius:9,y:4)
            VStack {
                HStack(spacing:6) {
                    Image(systemName:"menubar.rectangle")
                    Text("实时预览").font(.system(size:11.5,weight:.medium))
                    if f.clearBackground { Text("·  透明").font(.system(size:11.5,weight:.medium)) }
                    Spacer()
                    Text(f.label).font(.system(size:12,weight:.medium))
                }.foregroundStyle(.white.opacity(0.91))
                Spacer()
            }.padding(.horizontal,16).padding(.vertical,12)
        }
        .frame(height:123)
        .clipShape(RoundedRectangle(cornerRadius:17,style:.continuous))
        .accessibilityElement(children:.combine)
    }
}
struct PresetsView: View {
    @ObservedObject var studio:Studio
    private func tile(_ f:Face)->some View {
        let index = studio.prefs.faces.firstIndex(where:{$0.id == f.id}) ?? 0
        let active = f.id == studio.current.id
        return Button{studio.choose(index)} label:{
            HStack(spacing:9){
                ZStack {
                    Silkscreen(style:f.style)
                    switch f.style {
                    case .orbit:
                        HStack(spacing:4){Circle().strokeBorder(f.accent,lineWidth:2).frame(width:9,height:9)
                            Capsule().fill(.white).frame(width:17,height:3)}
                            .padding(.horizontal,6).frame(height:17).background(.black.opacity(0.85),in:Capsule())
                    case .blocks:
                        HStack(spacing:2){
                            ForEach(0..<3,id:\.self){i in RoundedRectangle(cornerRadius:3)
                                .fill(i == 1 ? f.accent : Color(rgb:0x162336)).frame(width:i==1 ? 18:9,height:15)}
                        }
                    case .airy:
                        Image(systemName:"sparkles").font(.system(size:15,weight:.semibold)).foregroundStyle(f.accent)
                    }
                }.frame(width:58,height:31).clipShape(RoundedRectangle(cornerRadius:7))
                Text(f.label).font(.system(size:13,weight:.medium)).lineLimit(1)
                Spacer(minLength:0)
                if active { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.accentColor) }
            }.padding(.horizontal,8).frame(width:187,height:45)
        }.buttonStyle(PickTile(selected:active))
    }
    var body:some View {
        HStack(spacing:8) {
            ScrollViewReader{proxy in
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:8){ForEach(studio.prefs.faces){ f in tile(f).id(f.id) }}
                }.onChange(of:studio.current.id,initial:true){_,v in proxy.scrollTo(v,anchor:.center)}
            }
            Menu{
                Button("复制为新表盘"){studio.duplicate()}.disabled(studio.prefs.faces.count>=12)
                Button("新建「专注与电量」表盘"){studio.duplicate(dynamic:true)}.disabled(studio.prefs.faces.count>=12)
                Button("恢复此款默认样式"){
                    let keep=studio.current.id
                    var f = Face.templates.first{$0.style==studio.current.style} ?? Face.templates[0]
                    f.id=keep; studio.current=f
                }
                if studio.prefs.chosen>=3{
                    Divider()
                    Button("删除这份副本",role:.destructive){studio.removeCopy()}
                }
            }label:{Image(systemName:"ellipsis.circle").font(.system(size:17)).frame(width:33,height:32)}
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("复制或还原表盘")
        }.frame(height:47)
    }
}
struct ThemeField:View {
    @ObservedObject var studio:Studio
    @State private var draft=""
    @FocusState private var editing:Bool
    private var invalid:Bool {editing && !draft.isEmpty && ThemeHex.parse(draft)==nil}
    private func commit(){
        if let rgb=ThemeHex.parse(draft),rgb != studio.current.tint {studio.current.tint=rgb}
        draft=ThemeHex.string(studio.current.tint)
    }
    var body:some View{
        TextField("#RRGGBB",text:$draft)
            .textFieldStyle(.roundedBorder).font(.system(size:12,design:.monospaced))
            .focused($editing).frame(width:88)
            .foregroundStyle(invalid ? Color.red : .primary)
            .accessibilityLabel("HEX 主题色").help("输入六位色值，或输入三位色值后按回车")
            .onChange(of:studio.current.tint,initial:true){_,v in
                if !editing || ThemeHex.parse(draft,allowShort:false) != v {draft=ThemeHex.string(v)}
            }
            .onChange(of:draft){_,s in
                if editing,let rgb=ThemeHex.parse(s,allowShort:false),rgb != studio.current.tint {
                    studio.current.tint=rgb
                }
            }
            .onSubmit{commit();editing=false}
            .onChange(of:editing){_,active in if !active {commit()} }
    }
}
struct PaletteView:View {
    @ObservedObject var studio:Studio
    @State private var show=false
    var body:some View {
        HStack(spacing:6){
            Text("主题色").fontWeight(.medium).fixedSize()
            ForEach(tints,id:\.self){c in
                Button{studio.current.tint=c}label:{
                    Circle().fill(Color(rgb:c))
                        .overlay(Circle().strokeBorder(.black.opacity(0.085)))
                        .frame(width:19,height:19)
                        .padding(2)
                        .overlay(Circle().strokeBorder(studio.current.tint == c ? Color.primary : Color.clear,lineWidth:1.3))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("主题色 \(tints.firstIndex(of:c)!+1)")
            }
            Divider().frame(height:17)
            ColorPicker("自定义颜色",selection:Binding(get:{studio.current.accent},set:{studio.current.tint=$0.intRGB}),supportsOpacity:false)
                .fixedSize().help("打开系统调色板，可用吸管取色")
            ThemeField(studio:studio).id(studio.current.id)
            Spacer(minLength:1)
            Toggle("透明",isOn:$studio.current.clearBackground).toggleStyle(.button)
                .help("隐藏表盘底色、边框和分隔线，保留图案与文字")
            Toggle("紧凑",isOn:$studio.current.narrow).toggleStyle(.button)
                .help("减少表盘宽度，模块样式合为一条")
            Button("外观"){show.toggle()}
                .buttonStyle(.bordered).controlSize(.regular).fixedSize()
                .popover(isPresented:$show,arrowEdge:.bottom){
                    VStack(alignment:.leading,spacing:15){
                        Text("表盘外观").font(.headline)
                        TextField("名称",text:Binding(get:{studio.current.label},set:{studio.current.label=String($0.prefix(16))}))
                            .textFieldStyle(.roundedBorder)
                        Picker("样式",selection:$studio.current.style){ForEach(Style.allCases,id:\.self){Text($0.rawValue).tag($0)}}
                            .pickerStyle(.segmented)
                        Picker("图标",selection:$studio.current.icons){ForEach(IconStyle.allCases,id:\.self){Text($0.rawValue).tag($0)}}
                            .pickerStyle(.segmented)
                        Picker("字体",selection:$studio.current.font){ForEach(Lettering.allCases,id:\.self){Text($0.rawValue).tag($0)}}
                            .pickerStyle(.segmented)
                        Toggle("透明背景",isOn:$studio.current.clearBackground)
                        Group{
                            HStack{Text("圆角");Slider(value:$studio.current.radius,in:0...11,step:1)}
                            HStack{Text("底色浓度");Slider(value:$studio.current.alpha,in:0.25...1)}
                        }.disabled(studio.current.clearBackground)
                    }.padding(18).frame(width:296)
                }
        }.frame(height:30)
    }
}
struct LayoutView:View {
    @ObservedObject var studio:Studio
    private var selected:Part {studio.current.parts[studio.slot]}
    @ViewBuilder private func slotIcon(_ p:Part)->some View{
        switch p{
        case .battery:BatteryGauge(status:BatteryStatus(studio.readout.metrics),style:studio.current.icons)
        case .focus:FocusGauge(clock:studio.readout.clock,style:studio.current.icons)
        case .tray:TrayGlyph(style:studio.current.icons)
        case .mood:MoodGlyph(name:studio.current.mood,style:studio.current.icons,size:13)
        default:Image(systemName:p.icon)
        }
    }
    private func slotButton(_ i:Int) -> some View {
        let p=studio.current.parts[i]
        return Button{studio.slot=i}label:{
            HStack(spacing:9){
                Text(positions[i]).font(.system(size:11.5)).foregroundStyle(.secondary)
                slotIcon(p).font(.system(size:13,weight:.medium)).frame(width:18)
                Text(p.name).font(.system(size:13,weight:.medium))
            }.frame(maxWidth:.infinity,minHeight:39)
        }.buttonStyle(PickTile(selected:studio.slot==i))
    }
    @ViewBuilder private var controls:some View {
        switch selected{
        case .signature:
            Text("个性签名").fontWeight(.medium)
            TextField("最多 10 个字符",text:Binding(get:{studio.current.signature},set:{studio.current.signature=String($0.prefix(10))}))
                .textFieldStyle(.roundedBorder).frame(width:205)
            Spacer()
            Text("点按表盘打开应用").foregroundStyle(.secondary).font(.callout)
        case .mood: MoodPicker(studio:studio)
        case .battery:
            let status=BatteryStatus(studio.readout.metrics)
            BatteryGauge(status:status,zoom:1.25,style:studio.current.icons)
            Text(status.description).monospacedDigit()
            Spacer()
            Text("电量 ≤ 20% 变黄，≤ 10% 变红，充电时变绿").foregroundStyle(.secondary).font(.callout)
        case .focus:
            let clock=studio.readout.clock
            Text("专注时长")
            Stepper("\(studio.prefs.minutes) 分钟",value:Binding(get:{studio.prefs.minutes},set:studio.setDuration),in:1...120)
                .help("调整总时长，保留已专注的时间")
            Spacer()
            FocusGauge(clock:clock,style:studio.current.icons)
            Text(clock.state.rawValue+" · "+clock.display).monospacedDigit().foregroundStyle(.secondary)
            Button(clock.actionTitle){studio.switchTimer()}
            Button("重置"){studio.resetTimer()}
        case .tray:
            Text("点按表盘任意位置，直接打开常用应用。").foregroundStyle(.secondary)
            Spacer()
            Button("整理应用"){studio.pane = .tray}
        default:
            Image(systemName:"info.circle").foregroundStyle(.secondary)
            Text(selected.details).font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack{
                Text("组件布局").font(.system(size:13,weight:.semibold))
                Spacer()
                Text("先选位置，再选组件  ·  点按表盘打开收纳应用").font(.system(size:12)).foregroundStyle(.secondary)
            }
            HStack(spacing:8){ForEach(0..<3,id:\.self){i in slotButton(i)}}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:6),spacing:7){
                ForEach(Part.allCases){p in
                    Button{studio.current.put(p,into:studio.slot)}label:{
                        VStack(spacing:5){
                            Group{
                                switch p{
                                case .tray:TrayGlyph(style:studio.current.icons,zoom:1.23)
                                case .mood:MoodGlyph(name:studio.current.mood,style:studio.current.icons,size:16)
                                case .focus:FocusGauge(clock:studio.readout.clock,zoom:1.28,style:studio.current.icons)
                                case .battery:BatteryGauge(status:BatteryStatus(studio.readout.metrics),zoom:1.22,style:studio.current.icons)
                                default:Image(systemName:p.icon).font(.system(size:16,weight:.medium))
                                }
                            }.frame(height:18).accessibilityHidden(true)
                            Text(p.name).font(.system(size:12))
                        }.frame(maxWidth:.infinity,minHeight:53)
                    }.buttonStyle(PickTile(selected:p==selected)).help(p.details)
                        .disabled(p == .empty && selected != .empty && studio.current.parts.filter{$0 != .empty}.count==1)
                }
            }
            HStack(spacing:10){controls}.frame(minHeight:33).padding(.top,3)
        }
    }
}
struct StatusSettings:View{
    @ObservedObject var studio: Studio
    var body:some View{
        VStack(alignment:.leading,spacing:18){
            VStack(alignment:.leading,spacing:13){
                HStack{
                    Label("折叠其他应用图标",systemImage:"menubar.arrow.up.rectangle").font(.headline)
                    Text("实验功能").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Toggle("显示分隔符",isOn:Binding(get:{studio.prefs.allowsFold},set:{flag in studio.setFold(false); studio.prefs.allowsFold=flag}))
                        .toggleStyle(.switch)
                }
                Divider()
                Text("开启后，按住 ⌘ 把要收起的图标拖到分隔箭头左边，让 MenuMuse 表盘留在右侧。点击箭头可折叠或展开。")
                Text("实际收起范围取决于屏幕宽度和系统布局。若表盘被收起，点系统的 « 或重新打开 MenuMuse 即可恢复。")
                    .font(.callout).foregroundStyle(.secondary)
                if studio.prefs.allowsFold{
                    Button(studio.collapsed ? "全部展开":"折叠左侧图标"){studio.setFold(!studio.collapsed)}
                }
            }.padding(17).boxCard()
            VStack(alignment:.leading,spacing:14){
                Text("表盘交互").font(.headline)
                HStack { Text("单击任意位置"); Spacer(); Text("打开收纳的应用").foregroundStyle(.secondary) }
                HStack { Text("右键点按"); Spacer(); Text("编辑表盘").foregroundStyle(.secondary) }
                Divider()
                HStack { Text("系统图标"); Spacer()
                    Button("打开系统菜单栏设置…"){
                        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!)
                    }
                }
            }.padding(17).boxCard()
            HStack{Text("MenuMuse  0.5.0").font(.caption).foregroundStyle(.secondary);Spacer()
                Button("退出 MenuMuse"){NSApp.terminate(nil)}}
        }
    }
}
struct EditorView: View {
    @ObservedObject var studio:Studio
    var body:some View{
        VStack(spacing:0){
            HStack{
                Spacer().frame(width:82)
                Spacer()
                Picker("设置",selection:$studio.pane){ForEach(Pane.allCases,id:\.self){p in Text(p.rawValue).tag(p)}}
                    .pickerStyle(.segmented).labelsHidden().frame(width:360)
                Spacer()
                Button("完成"){studio.dismissEditor?()}.buttonStyle(.borderedProminent).frame(width:82,alignment:.trailing).controlSize(.regular)
            }.padding(.horizontal,19).frame(height:55)
            if studio.pane == .icons {
                IconManagerView()
            } else {
              ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:14){
                    CoverView(studio:studio)
                    switch studio.pane{
                    case .icons:EmptyView()
                    case .faces:
                        PresetsView(studio:studio)
                        PaletteView(studio:studio)
                        Divider()
                        LayoutView(studio:studio)
                    case .tray:
                        ToolTrayEditor().padding(18).boxCard()
                        HStack {
                            Label("工具夹保存打开应用的快捷入口。",systemImage:"info.circle")
                                .font(.callout).foregroundStyle(.secondary)
                            Spacer()
                            Button("管理菜单栏图标"){studio.pane = .icons}.buttonStyle(.link)
                        }
                    case .settings:StatusSettings(studio:studio)
                    }
                }.padding(.horizontal,24).padding(.bottom,20)
              }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .background(Color(nsColor:.windowBackgroundColor))
    }
}
