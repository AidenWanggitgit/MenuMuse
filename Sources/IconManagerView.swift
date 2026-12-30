import AppKit
import SwiftUI

private struct IconAppTile: View {
    let row: MenuAppRow
    let marked: Bool
    let inTray: Bool
    let issue: String?
    let change: () -> Void
    @State private var hover=false

    private var status:String {
        if row.setting?.stillVisible == true {return "图标仍显示"}
        if issue != nil {return "需重试"}
        if row.url == nil {return "未匹配应用"}
        return row.detail
    }
    private var color:Color {
        if issue != nil || row.setting?.stillVisible==true || row.url==nil {return .orange}
        return .secondary
    }
    var body:some View{
        Button(action:change){
            HStack(spacing:9){
                Image(systemName:marked ? "checkmark.circle.fill":"circle")
                    .font(.system(size:16,weight:marked ? .medium:.regular))
                    .foregroundStyle(marked ? Color.accentColor : Color.secondary.opacity(0.5))
                Image(nsImage:row.icon).resizable().scaledToFit().frame(width:30,height:30)
                VStack(alignment:.leading,spacing:2){
                    Text(row.name).font(.system(size:13,weight:.medium)).lineLimit(1)
                    if inTray {Text("已在工具夹").font(.system(size:10.5)).foregroundStyle(.secondary)}
                }
                Spacer(minLength:2)
                Text(status).font(.system(size:11.5)).foregroundStyle(color).fixedSize()
            }.padding(.horizontal,11).frame(height:48)
            .background(RoundedRectangle(cornerRadius:10,style:.continuous)
                .fill(marked ? Color.accentColor.opacity(0.085) : Color.primary.opacity(hover ? 0.07:0.035)))
            .overlay(RoundedRectangle(cornerRadius:10,style:.continuous)
                .strokeBorder(marked ? Color.accentColor.opacity(0.6):Color.primary.opacity(0.045)))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover=$0}
        .accessibilityLabel(row.name+"，"+status)
        .accessibilityValue(marked ? "已选":"未选")
        .accessibilityAddTraits(marked ? [.isSelected] : [])
        .help(issue ?? (row.setting?.stillVisible == true ? "系统开关已关闭，但菜单栏仍有同名图标。请检查应用自身的显示选项。" : row.url?.path ?? "没有找到可打开的应用，仅可恢复显示。"))
        .disabled(!row.selectable)
    }
}

struct IconManagerView:View{
    @ObservedObject private var manager=MenuIconManager.shared
    @ObservedObject private var tray=TrayLibrary.shared
    private var header:some View{
        HStack(spacing:10){
            VStack(alignment:.leading,spacing:5){
                Text("图标收纳").font(.system(size:22,weight:.semibold))
                Text("勾选要收起的应用，点表盘仍能打开它们。").foregroundStyle(.secondary)
            }
            Spacer()
            if manager.busy {ProgressView().controlSize(.small)}
            if manager.supported && !manager.authorized {
                Button("开启辅助功能…"){manager.requestAccess()}.buttonStyle(.borderedProminent)
            }else{
                Button{manager.sync()}label:{Label("同步列表",systemImage:"arrow.clockwise")}
                    .disabled(manager.busy || !manager.supported)
            }
        }
    }
    private var notice:some View{
        HStack(spacing:8){
            Image(systemName:manager.authorized ? "menubar.rectangle":"lock").foregroundStyle(.secondary)
            if !manager.supported {
                Text(IconAccessError.unsupported.localizedDescription)
            } else if !manager.authorized {
                Text("首次需授权 MenuMuse 读写系统的菜单栏开关。当前可先选择应用，授权后再应用。")
                Spacer(minLength:0)
                Button("已开启"){manager.checkTrust();if manager.authorized{manager.sync()}}.buttonStyle(.link)
            } else {
                Text("同步时会打开「系统设置 → 菜单栏」。仅菜单栏应用收起后可能退出。")
                Spacer()
                Button("系统设置"){NSWorkspace.shared.open(MenuIconManager.settingsURL)}.buttonStyle(.link)
            }
        }.font(.system(size:12)).padding(.horizontal,11).frame(maxWidth:.infinity,minHeight:36,alignment:.leading)
        .background(Color.primary.opacity(0.038),in:RoundedRectangle(cornerRadius:9))
    }
    private var toolbar:some View{
        HStack(spacing:12){
            if manager.loaded {
                Picker("筛选",selection:$manager.filter){
                    ForEach(IconFilter.allCases,id:\.self){f in Text(f.rawValue).tag(f)}
                }.pickerStyle(.segmented).labelsHidden().frame(width:285)
            } else {
                Text("本机候选应用").fontWeight(.medium)
            }
            Spacer(minLength:5)
            HStack(spacing:5){
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索应用",text:$manager.search).textFieldStyle(.plain)
                if !manager.search.isEmpty {
                    Button{manager.search=""}label:{Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}
                        .buttonStyle(.plain).accessibilityLabel("清空搜索")
                }
            }.padding(.horizontal,8).frame(width:172,height:26).boxCard(7)
            Button(manager.allSelected ? "取消全选" : "全选"){manager.selectPage()}
                .fixedSize().buttonStyle(.link).disabled(manager.visibleIDs.isEmpty)
        }.disabled(manager.busy)
    }
    @ViewBuilder private var grid:some View{
        let rows=manager.filtered
        if rows.isEmpty {
            VStack(spacing:10){
                Image(systemName:"magnifyingglass").font(.title).foregroundStyle(.secondary)
                Text(manager.busy ? "正在同步…" : manager.search.isEmpty ? "这里没有应用" : "没有匹配的应用")
                    .foregroundStyle(.secondary)
                if !manager.search.isEmpty || manager.filter != .all {
                    Button("查看全部"){manager.filter = .all;manager.search=""}
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else {
            ScrollView {
                LazyVGrid(columns:[GridItem(.flexible(),spacing:9),GridItem(.flexible())],spacing:7){
                    ForEach(rows){row in
                        IconAppTile(row:row,marked:manager.selected.contains(row.id),
                            inTray:row.url.map{tray.containsShortcut($0)} ?? false,
                            issue:manager.errors[row.id]){manager.toggle(row.id)}
                    }
                }.padding(.vertical,2).padding(.trailing,3)
            }.disabled(manager.busy)
        }
    }
    private var footer:some View{
        let selection=manager.selectedRows
        let ready=manager.loaded && manager.authorized && !manager.busy
        return VStack(alignment:.leading,spacing:9){
            if !manager.info.isEmpty {
                HStack(spacing:8){
                    Text(manager.info).font(.system(size:12)).lineLimit(2).foregroundStyle(.secondary)
                    Spacer()
                    if manager.canUndo {
                        Button("撤销上次更改"){manager.undo()}.buttonStyle(.link).disabled(!ready)
                    }
                }
            }
            HStack(spacing:10){
                Text("已选 \(selection.count) 项").fontWeight(.medium).monospacedDigit()
                if !selection.isEmpty {
                    Button("清空"){manager.selected.removeAll()}.buttonStyle(.link).disabled(manager.busy)
                }
                Spacer()
                Button("恢复显示"){manager.apply(allow:true)}
                    .disabled(!ready || !selection.contains(where:{$0.setting?.allowed==false}))
                    .help("重新允许所选应用在菜单栏显示，保留工具夹入口")
                Button("收纳所选"){manager.apply(allow:false)}
                    .buttonStyle(.borderedProminent)
                    .disabled(!ready || selection.isEmpty || selection.contains(where:{$0.url==nil}))
                    .help("关闭所选应用的菜单栏显示，并将它们加入工具夹。未匹配到应用的项目不能收纳。")
            }
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:13){
            header
            notice
            toolbar
            grid.frame(maxWidth:.infinity,maxHeight:.infinity)
            Divider()
            footer
        }.padding(.horizontal,24).padding(.top,6).padding(.bottom,20)
        .onAppear{manager.appear()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in manager.returned()}
    }
}
