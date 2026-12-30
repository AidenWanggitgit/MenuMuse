import SwiftUI

private struct MoodIcon: Identifiable, Sendable {
    let id: String
    let title: String
    init(_ symbol: String, _ title: String) { self.id = symbol; self.title = title }
}

private struct MoodGroup: Identifiable, Sendable {
    let id: String
    let icons: [MoodIcon]
    init(_ title: String, _ icons: [MoodIcon]) { self.id = title; self.icons = icons }
}

private let moodGroups: [MoodGroup] = [
    MoodGroup("自然", [
        .init("cat.fill", "小猫"), .init("dog.fill", "小狗"),
        .init("pawprint.fill", "爪印"), .init("bird.fill", "小鸟"),
        .init("hare.fill", "兔子"), .init("tortoise.fill", "乌龟"),
        .init("fish.fill", "小鱼"), .init("ant.fill", "蚂蚁"),
        .init("ladybug.fill", "瓢虫"), .init("lizard.fill", "蜥蜴"),
        .init("fossil.shell.fill", "贝壳化石"), .init("teddybear.fill", "小熊"),
        .init("carrot.fill", "胡萝卜"), .init("leaf.fill", "绿叶"),
        .init("tree.fill", "大树"), .init("laurel.leading", "月桂枝")
    ]),
    MoodGroup("心情", [
        .init("heart.fill", "爱心"), .init("heart.slash.fill", "心碎"),
        .init("face.smiling", "微笑"), .init("face.dashed", "隐身"),
        .init("sparkles", "闪闪发光"), .init("star.fill", "星星"),
        .init("flame.fill", "热情"), .init("bolt.fill", "充满活力"),
        .init("zzz", "犯困"), .init("moon.zzz.fill", "晚安"),
        .init("hand.thumbsup.fill", "点赞"), .init("hand.wave.fill", "挥手"),
        .init("hands.clap.fill", "鼓掌"), .init("gift.fill", "礼物"),
        .init("crown.fill", "皇冠"), .init("party.popper.fill", "庆祝")
    ]),
    MoodGroup("天气", [
        .init("sun.max.fill", "晴天"), .init("moon.stars.fill", "月夜"),
        .init("sunrise.fill", "日出"), .init("sunset.fill", "日落"),
        .init("cloud.sun.fill", "多云"), .init("cloud.fill", "阴天"),
        .init("cloud.moon.fill", "夜间多云"), .init("cloud.rain.fill", "下雨"),
        .init("cloud.bolt.fill", "雷电"), .init("snowflake", "雪花"),
        .init("rainbow", "彩虹"), .init("wind", "微风"),
        .init("tornado", "龙卷风"), .init("cloud.fog.fill", "起雾"),
        .init("drop.fill", "水滴"), .init("umbrella.fill", "雨伞")
    ]),
    MoodGroup("旅行", [
        .init("paperplane.fill", "纸飞机"), .init("airplane", "飞机"),
        .init("car.fill", "自驾"), .init("bicycle", "单车"),
        .init("bus.fill", "巴士"), .init("tram.fill", "电车"),
        .init("ferry.fill", "渡轮"), .init("sailboat.fill", "帆船"),
        .init("suitcase.fill", "行李箱"), .init("map.fill", "地图"),
        .init("globe.asia.australia.fill", "地球"), .init("location.fill", "方向"),
        .init("mountain.2.fill", "山峰"), .init("tent.fill", "露营"),
        .init("beach.umbrella.fill", "海滩"), .init("water.waves", "海浪")
    ]),
    MoodGroup("日常", [
        .init("cup.and.saucer.fill", "咖啡"), .init("mug.fill", "马克杯"),
        .init("fork.knife", "用餐"), .init("birthday.cake.fill", "生日蛋糕"),
        .init("house.fill", "居家"), .init("sofa.fill", "休息"),
        .init("bed.double.fill", "睡眠"), .init("alarm.fill", "闹钟"),
        .init("book.fill", "读书"), .init("graduationcap.fill", "学习"),
        .init("briefcase.fill", "上班"), .init("laptopcomputer", "电脑"),
        .init("chevron.left.forwardslash.chevron.right", "编程"), .init("lightbulb.fill", "灵感"),
        .init("pencil", "写作"), .init("bag.fill", "购物")
    ]),
    MoodGroup("兴趣", [
        .init("gamecontroller.fill", "游戏"), .init("headphones", "听歌"),
        .init("music.note", "音符"), .init("guitars.fill", "吉他"),
        .init("mic.fill", "唱歌"), .init("camera.fill", "摄影"),
        .init("film.fill", "电影"), .init("paintpalette.fill", "绘画"),
        .init("theatermasks.fill", "戏剧"), .init("puzzlepiece.fill", "拼图"),
        .init("dice.fill", "骰子"), .init("basketball.fill", "篮球"),
        .init("soccerball", "足球"), .init("tennisball.fill", "网球"),
        .init("dumbbell.fill", "健身"), .init("trophy.fill", "奖杯")
    ])
]

let moods: [String] = moodGroups.flatMap { $0.icons.map(\.id) }

func moodTitle(_ symbol: String) -> String {
    for group in moodGroups {
        if let item = group.icons.first(where: { $0.id == symbol }) { return item.title }
    }
    return "自选图案"
}

private func moodGroupIndex(_ symbol: String) -> Int {
    moodGroups.firstIndex { $0.icons.contains { $0.id == symbol } } ?? 0
}

@MainActor struct MoodPicker: View {
    @ObservedObject var studio: Studio
    @State private var category: Int

    init(studio: Studio) {
        self.studio = studio
        _category = State(initialValue: moodGroupIndex(studio.current.mood))
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                Text("心情图案").fontWeight(.medium)
                Spacer()
                MoodGlyph(name:studio.current.mood,style:studio.current.icons,size:12).accessibilityHidden(true)
                Text(moodTitle(studio.current.mood))
            }.font(.system(size: 12)).foregroundStyle(.secondary)
            Picker("图案类别", selection: $category) {
                ForEach(moodGroups.indices, id: \.self) { i in
                    Text(moodGroups[i].id).tag(i)
                }
            }.pickerStyle(.segmented).labelsHidden().controlSize(.small)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 8), spacing: 5) {
                ForEach(moodGroups[category].icons) { item in
                    let selected = studio.current.mood == item.id
                    Button {
                        studio.current.mood = item.id
                    } label: {
                        MoodGlyph(name:item.id,style:studio.current.icons,size:14)
                            .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30)
                    }
                    .buttonStyle(PickTile(selected: selected))
                    .help(item.title)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .onChange(of: studio.current.id) { _, _ in category = moodGroupIndex(studio.current.mood) }
        .onChange(of: studio.current.mood) { _, symbol in category = moodGroupIndex(symbol) }
    }
}
