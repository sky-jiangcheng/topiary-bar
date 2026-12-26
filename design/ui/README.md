# design/ui/ — 按钮系统的决策日志

这一节分两轮：

* **第一轮（v1.32.0）几何统一**：用户反馈"**下拉界面和主面板的按钮大小不一，
  看着太难看了**"。
* **第二轮（本轮）色彩层级 + 多语言不截断**：用户反馈"**把按钮继续优化一下**"。

---

# 第一轮：几何统一

## 症状

同一个动作在两个界面里长得不一样：

| 位置 | 原状态 |
|---|---|
| 弹窗底栏 | 主行动用系统 `.glassProminent`（自带内边距与字号），次级用 `.glass`，退出用另一套自绘样式 |
| 主面板详情页 | 「打开 / 常驻菜单栏 / 退出」三种按钮各自手写 padding + 字号 + 圆角 |
| 弹窗行内 | `MicroActionButtonStyle`，又一套尺寸 |

六个互不相干的 `ButtonStyle`（`ModernProminentButtonStyle` /
`ModernSecondaryButtonStyle` / `ModernWarningButtonStyle` /
`SubtleSecondaryButtonStyle` / `SubtleDestructiveButtonStyle` /
`MicroActionButtonStyle`），每个自带一套几何。

## 根因

**系统 glass 按钮样式自带度量。** 这是最初误判的方向：以为"用系统 glass 按钮
材质"就能统一外观，结果系统按钮的 padding/字号由 AppKit 决定，和应用自绘按钮
混用时必然错位——材质统一了，几何反而更乱。

所以结论是：**材质可以借，几何不能借。**

## 做法

### 1. 几何收口到一处

`Theme.Control` 成为唯一的度量来源：

```swift
enum Control {
    static let buttonHeight: CGFloat = 30      // 详情页 / 底栏 / 提示块
    static let buttonRadius: CGFloat = 8
    static let buttonHPadding: CGFloat = 12
    static let buttonFont: CGFloat = 13

    static let compactHeight: CGFloat = 24      // 列表行内
    static let compactRadius: CGFloat = 6
    static let compactHPadding: CGFloat = 8
    static let compactFont: CGFloat = 11

    static let iconButtonSize: CGFloat = 24     // 圆形图标按钮（关闭/移除）
    static let inlineIconButtonSize: CGFloat = 18  // 输入框内的清除按钮
}
```

### 2. 一个动作按钮样式

`ActionButtonStyle(variant:size:)`，`variant` ∈ primary / secondary /
destructive，`size` ∈ regular / compact。macOS 26+ 在**自有的 frame 内**贴
`.glassEffect` 材质（primary 用 `.regular.tint(Color.accentColor)`），
macOS 14/15 走自绘填充。材质只改外观，不改尺寸。

### 3. 删掉六个旧样式

`ModernProminentButtonStyle` / `ModernSecondaryButtonStyle` /
`ModernWarningButtonStyle` / `SubtleSecondaryButtonStyle` /
`SubtleDestructiveButtonStyle` / `MicroActionButtonStyle` 全部删除，
连同 `glassProminentAction` / `glassSecondaryAction` 两个 helper。

### 4. 弹窗底栏改成 `Label`

原来底栏三个按钮各自手写 `HStack` + 各自字号，改成统一 `Label`，字号图标
由 `ActionButtonStyle` 的 `.labelStyle(.titleAndIcon)` 与 font token 决定。

## 实测（脚本量像素，非肉眼）

`design/ui/measure_buttons.py` 用 `screencapture -l <windowID>` 的成图做
连通域分析：蓝色填充块 = 主按钮，橙色描边环 = 危险按钮描边。阴影边距由
CGWindowList 的窗口尺寸反推，输出单位是**应用点**。

| 位置 | 按钮 | 实测高度 | 期望 |
|---|---|---|---|
| 弹窗 | 打开主窗口（primary） | **30.0 pt** | 30 |
| 弹窗 | 设置（secondary） | **30 pt**（描边 491..520） | 30 |
| 弹窗 | 退出（destructive） | **30 pt**（描边 493..521，字形基线与主面板同偏移） | 30 |
| 弹窗行内 | 打开 / 退出（compact） | **24.0 pt** | 24 |
| 主面板详情页 | 打开 / 常驻菜单栏 / 退出 | **30 / 30 / 30 pt**（AX 几何） | 30 |
| 主面板常驻区 | 退出（compact） | **24.0 pt**（AX 几何） | 24 |

主面板用 AX 直接读按钮 frame（`AXUIElementCopyAttributeValue` 的
position/size），弹窗的 popover 宿主不进 AX 树，改走像素测量。

## 取证踩的坑

* **`screencapture -l` 带 46 pt 阴影边距**，图像比窗口大。边距要从
  CGWindowList 的窗口尺寸反推，不能写死——key 窗口的阴影比 inactive 窗口大，
  同一套常量在两张图上会算出不同结果。
* **AX 里静态文本走 `value` 不走 `title`**，按 title 找会找不到侧栏条目。
* **AX 无法选中 SwiftUI `List` 的行**：行只有 `AXShowDefaultUI` /
  `AXShowAlternateUI`，没有 `AXPress`；改设 `AXSelected` 才切到详情页。
* **inactive 窗口的强调色被去饱和**，主面板截出来是灰的，必须先
  `NSRunningApplication.activate` 再截，否则颜色量不到。
* **`ImageRenderer` 渲染含 `ScrollView` 的视图得到空白 PNG**——所以无头渲染
  这条路对详情页走不通，改用真机 + AX / 像素。

## 防回归

`Tests/topiary-bar-tests/ButtonGeometryTests.swift` 断言结构而不是快照：

* `Theme.Control` 的 regular/compact/icon 三档是严格递减的；
* Views 目录里除了 `Theme.swift` 不得自定义 `ButtonStyle`；
* 所有 `.buttonStyle(...)` 只能是 `ActionButtonStyle` / `HoverIconButtonStyle`
  （`.plain` 仅限图标选择器的 48 pt 磁贴，它不是动作按钮）；
* `HoverIconButtonStyle(size:)` 只能传 `Theme.Control.*`，不许写字面量
  （18/20/22/24 各处不一就是这么来的）；
* `PopoverView` 与 `ContentView` 都必须用 `ActionButtonStyle`。

## 复现

```bash
# 像素测量
python3 design/ui/measure_buttons.py shot.png:386x546    # 弹窗，WxH = 窗口点数
python3 design/ui/measure_buttons.py shot.png:700x552    # 主窗口

# 门禁
swift build && swift test
python3 tools/generate_app_icon.py --verify-assets --variant v7-glass
python3 tools/generate_app_icon.py --check-brand
```

---

# 第二轮：色彩层级 + 多语言不截断

## 症状 A：状态按钮和危险按钮是同一个橙

主面板详情页一行三个按钮，「取消常驻」和「退出」**用的是同一个橙**
（`isHighlighted` 走 `Theme.Color.warning`，`destructive` 也走 `Theme.Color.warning`）。
脚本量像素实测：两个字形的中位色都是 **(225, 154, 76)**。

这违反 `Theme.Color` 里写死的颜色预算：**橙 = 危险**，而"取消常驻"是一个
**可撤销的状态**，不是危险动作。用户扫一眼分不出"点它能撤回"和"点它会杀掉应用"。

## 症状 B：德语下按钮文案被截断

切到德语后，详情页那一行放不下三只按钮，`HStack` 不换行、只压缩文字，
「Nicht mehr pinnen」被截成 **「Nicht mehr…」**——按钮不再说明自己干什么。
（中文「取消常驻」4 个字、西语「Dejar de fijar」都放得下，所以只有德/西语会犯。）

## 做法

### 1. 颜色预算写成调色板（`Theme.Color.State` / `Theme.Color.Danger`）

| 角色 | 用色 | 理由 |
|---|---|---|
| primary | 系统强调色（蓝） | 一个界面上唯一的饱和元素 = 这界面的主打动作 |
| secondary（含状态） | **无色相**（中性填充 + 中性文字） | 状态由**文案 + 图标**承载，填充只说"这个现在是开的" |
| destructive | 橙（唯一的危险色） | 唯一一个可以带危险色的控件 |

**为什么状态不借用蓝色**：蓝是这个界面的主打动作，再来一个蓝色控件，
"哪一个是主"就糊了。
**为什么状态不借用橙色**：橙色属于危险，状态借用它等于让"可撤销"和"会删除"
长得一样——这正是本轮要修的那个 bug。
**为什么不借用品牌绿**：绿色是产品自述色（图标/官网/内存读数），**绝不做控件色**。

### 2. 颜色逻辑提成可测的静态函数

`ActionButtonStyle.labelColor / fillColor / borderColor / borderWidth` 是
`nonisolated static func`，单测可以直接问样式要颜色，而不是去 grep 源码。

### 3. 详情页行动行改成会换行的 `FlowRow`

`Theme.swift` 新增 `FlowRow: Layout`（约 50 行）：一行放不下就把按钮整体挪到
第二行，**不做文字压缩**。同时 `ActionButtonStyle` 的标签加 `.lineLimit(1)`，
因为按钮高度是固定的（30 / 24 pt），两行文字本来就会被裁掉。

实测：德语从「Nicht mehr…」变成完整的「Nicht mehr pinnen」，
按钮从 1 行变 2 行；中文/英文仍是 1 行 3 只按钮，视觉不变。

## 实测（脚本量像素，非肉眼）

`design/ui/measure_button_colors.py` 在真机截图上找三个按钮（主按钮 = 唯一的
蓝色实心块，危险按钮 = 唯一的橙色字形），分别取字形中位色并按色相分类
（chroma < 40 判 neutral，暖色判 danger，冷色判 accent）：

| 界面 | 按钮 | 改前 | 改后 |
|---|---|---|---|
| 主面板详情页 | 打开（primary） | rgb(52,120,246) accent | rgb(52,120,246) accent |
| 主面板详情页 | 取消常驻（状态） | rgb(105,78,55) **danger** ✗ | rgb(185,184,184) **neutral** ✓ |
| 主面板详情页 | 退出（destructive） | rgb(223,142,70) danger | rgb(126,89,58) danger |
| 弹窗底栏 | 设置（secondary） | — | rgb(231,231,231) neutral |
| 弹窗底栏 | 退出（destructive） | rgb(225,154,76) | rgb(241,162,76) danger（满强度） |
| 弹窗行内 | 打开（compact primary） | — | 填充 rgb(52,120,246) accent |
| 弹窗行内 | 退出（compact destructive） | — | rgb(241,162,76) danger |

脚本判据：`primary=accent && state=neutral && destructive=danger`，否则 FAIL。
改前跑同一脚本是 **FAIL**（状态被判成 danger），改后 **OK**。

尺寸没动，仍是第一轮那套：弹窗主按钮 30.0 pt、弹窗底栏 30 pt、
弹窗行内 24.0 pt、主面板详情页 30 / 30 / 30 pt。

## 防回归

* `Tests/topiary-bar-tests/ButtonColorBudgetTests.swift`（6 例，运行时断言）：
  状态标签在浅/深两种外观下 **chroma < 0.05**（无色相）；
  危险标签 chroma > 0.3 且 R>G>B（暖色）；状态与危险解析出来**不是同一个颜色**
  （距离 > 0.2）；危险填充的亮度增量**小于**状态填充（危险不能比状态更重）。
* `Tests/topiary-bar-tests/ButtonGeometryTests.swift`（+2 例，结构断言）：
  详情页行动行必须是 `FlowRow` 且**不得**是 `HStack`；按钮标签必须 `.lineLimit(1)`。

## 取证踩的坑（本轮新增）

* **inactive 窗口的强调色会被去饱和**：截主面板前必须 `NSRunningApplication.activate`，
  否则量到的是灰的强调色，对比度全错。
* **`screencapture -l` 的阴影边距随窗口状态变化**：key 窗口与 inactive 窗口的
  阴影大小不同，同一张图上算出的边距不一样，必须按 CGWindowList 的窗口尺寸反推。
* **合成点击打不开菜单栏图标**：`CGEvent` 拼出来的点击送不到状态项按钮，
  `System Events` 的 `click at` 也不行（它能点应用内的按钮，但点不到状态项）。
  最后用一个**临时启动钩子**把弹窗拉起来量完就删（删完 grep 验证）。
* **菜单栏状态项在 AX 里查不到**：应用自己的 AX 树只有应用菜单，
  系统级 AX 树在这台机器上没有权限，`System Events` 也只列得到部分进程。
  别在这条路上继续耗。

## 复现

```bash
# 颜色测量（截图 = screencapture -l <windowID>）
python3 design/ui/measure_button_colors.py shot.png:700x552   # 主窗口详情页

