# design/ui/ — 按钮几何统一的决策日志

这一轮解决的是用户反馈："**下拉界面和主面板的按钮大小不一，看着太难看了**"。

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
