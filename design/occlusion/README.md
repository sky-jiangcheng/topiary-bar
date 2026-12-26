# 启动就报「菜单栏空间不足」——排查与决策日志

现象：**每次启动**，主窗口上就挂着一条橙色警告「菜单栏空间不足」，主窗口
还会自己弹到前台。菜单栏其实很空，Topiary 的图标好好地待在菜单栏里。

## 判别性观测（先于任何解释）

| 观测 | 排除掉的可能 |
|---|---|
| 警告在启动瞬间出现，约 3 秒后自行消失 | "菜单栏真的满了"——满了不会自己好 |
| 警告消失的时刻，图标在菜单栏里好好的 | "图标被刘海吃了" |
| 主窗口每次启动都被弹到前台 | "只是 UI 没刷新" |

## 实测：把判定输入抓出来

给 `StatusBarVisibility` 临时挂上 `os_log`（`subsystem=com.jiangcheng.EasyBar`），
真机跑一遍，日志里同时有判定结果和输入几何：

```
08:30:23.632  TINY frame x=0.000000 y=0.000000 w=31.000000 h=0.000000 -> occluded
08:30:23.632  refresh: mainHidden=true wasHidden=false hiddenPins=0 hider=false
08:30:23.632  MAIN ITEM HIDDEN -> summoning window
08:30:26.633  frame x=929.000000 y=949.000000 w=31.000000 h=33.000000 -> visible
08:30:26.633  refresh: mainHidden=false wasHidden=true hiddenPins=0 hider=false
```

**根因**：AppKit 是异步放置状态项的。刚创建的状态项，其窗口此刻在屏幕原点、
**高度为 0**（`x=0, y=0, w=31, h=0`）——它还没有被摆到菜单栏上。老判定把
"尺寸塌成 0"读成"被系统挤掉了"，于是启动瞬间就宣布菜单栏满了，并把窗口
拽到前台；三秒后 AppKit 把它摆好（`x=929, y=949, w=31, h=33`），警告才自己消失。

## 探针：真的把菜单栏塞满，看系统怎么对待挤不下的项

`probes/2026-12-26-menubar-saturation-probe.swift` 造 40 个状态项把菜单栏撑爆，
逐帧记录每个窗口的 frame（`logs/2026-12-26-menubar-saturation-app.log`）：

| 状态 | frame | 结论 |
|---|---|---|
| 正常在栏内 | `x=929, y=949, w=31, h=33` | 贴着屏幕顶边 |
| **栏满、挤不下** | `x=0, y=-33, w=44, h=33` | **不是塌成 0**，是被停在屏幕外上方 |
| 刚创建未放置 | `x=0, y=0, w=31, h=0` | 高度 0、还没被摆 |

于是三种状态是可分的：

1. **高度 0** → 还没布局，**不能**当证据；
2. **满高但不在菜单栏位置**（停在屏幕外 / 陷进刘海缝）→ 真的被挤掉；
3. 其它 → 正常。

## 修法

* `StatusBarVisibility.visibility(of:on:)` 改成三态
  （`.visible` / `.occluded` / `.notPlaced`），"没证据"不再是"有罪"。
  几何判定拆成纯函数 `status(of:screenFrame:notchBand:)`，直接用上面量到的
  三组 frame 做单测。
* `VisibilityMonitor` 加两道闸：
  * **启动宽限**（2 秒内不判定）——放置是异步的，宽限期内的任何状态都不是证据；
  * **连续两次**命中才认遮挡——系统重排菜单栏时的一次瞬态不该闪警告。
* 状态项身份用 `ObjectIdentifier` + 强引用记账，回收的地址不会被后来者
  继承旧结论。

## 提示体验：报错块 → 可操作的提示

原来的橙色三角 + "空间不足"读起来像 App 坏了。现状：

* 标题改成陈述句（「菜单栏已经满了」），图标换成安静的 `eye.slash`；
* 正文一句话说清"退出或移除几个菜单栏应用，图标就会自己回来"；
* **新增一键腾出空间**：Topiary 自己钉在菜单栏里的常驻图标也是占位的一份，
  点一下就全部收回（`SettingsStore.unpinAll()`）——这是唯一不用去满世界
  找第三方应用就能立刻腾出空间的���作；
* 提示块抽成共享组件 `Views/OcclusionNotice.swift`，主窗口与弹窗两处同形。

## 已知边界（写下来，别再踩）

* **自动隐藏菜单栏**（System Settings 里开"自动隐藏并显示菜单栏"）时，
  菜单栏整体滑出屏幕，所有状态项的窗口都会跑到屏幕外上方——与"被挤掉"
  同一个签名。本实现会把这种情况判成遮挡；提示可关闭，鼠标移到屏幕顶
  菜单栏回来后状态即恢复。要彻底区分需要一个系统没有公开的"菜单栏是否
  隐藏"信号（试过 `com.apple.systemuiserver` / `com.apple.controlcenter`
  的 defaults 键，没有可靠的）。
* **菜单栏在启动时就满**：状态项从未被放置过，证据不足，本实现**不**报警
  （宁可漏报也不误报）。此时图标不可见，唤起路径是全局快捷键（⌃⌥M）
  与 Finder 重新打开。

## 复现命令

```bash
# 判定证据（真机）
/usr/bin/log stream --info --debug --style compact \
  --predicate 'subsystem == "com.jiangcheng.EasyBar"'

# 菜单栏塞满探针
swiftc -O -o /tmp/mbsat design/occlusion/probes/2026-12-26-menubar-saturation-probe.swift
/tmp/mbsat
```
