# 方块跑跳 Demo

关联策划 [[策划文档/RelaxDash 玩法策划 v0.1]]。

## 运行

1. 在 Godot 项目管理器点「导入」，选择 `D:\GameDevelop\Project\Godot\RelaxDash\project.godot`，打开工程。
2. 按 **F5** 运行。Chirp 播放《223 AM》，道路标线自动向左滚动，粉色方块留在画面左侧。
3. 在游戏画面内单击鼠标左键起跳。方块落地后可以再次跳跃。按 **F8** 停止运行。

## 工程结构

- `project.godot` 指定主场景和 360 × 640 竖屏尺寸，并将鼠标左键绑定到 `jump`。
- `demo/runner_demo.tscn` 包含主节点 `RunnerDemo`、道路 `Ground` 和方块 `Player`。
- `demo/runner_demo.gd` 每个物理帧推进标线偏移。左键在方块着地时赋予向上速度，重力使方块回落，落点固定在场景中的初始高度。

在场景树选中 `RunnerDemo`，检查器中可以修改 `Run Speed`（滚动速度）、`Jump Speed`（起跳速度）和 `Gravity`（重力）。

## 音乐时间线

工程启用 Chirp 0.1.0，源码位于 `addons/chirp`，GitHub 提交为 `860cf59d74c8afdf19567ecddff98d7b3d017540`。Chirp 扫描 `res://demo/Music`，运行时由场景的 `Music Event` 属性引用曲目。Demo 启动后以非空间音频播放一次，退出场景时停止。

1. 在 Godot 的 FileSystem 中选中 `demo/Music/しゃろう - 223 AM.tres`，打开底部 **Chirp Event**。
2. 点 **Play** 试听并查看波形。时间线以秒为单位。
3. 将 **Snap** 设为 **Off**，对着波形在目标位置右键选 **Marker**，在检查器填写 **Name** 并保存资源。确认 BPM 和首拍位置后，可以设 **Tempo** 并开启吸附。

歌曲沿用用户提供的 MP3，长度 196 秒。当前拍格使用 Chirp 默认速度，实际 BPM 和首拍位置待校对。谱面和计分按 [[开发文档/音频同步与节拍判定方案]] 另行接入。 [Chirp 时间线说明](https://github.com/Reshiramoo/chirp#timelines-and-interactive-music)

## 验证

Godot 4.7.2 下验证了自动滚动、左键起跳和落地后再次起跳。右键、空中再点和按住左键均不触发额外跳跃。D3D12 渲染检查确认 360 × 640 画面显示方块、背景、道路和移动标线。受限执行环境提示无法创建着色器缓存，画面检查通过。

Godot 4.7.2 无窗口测试通过。项目默认入口可运行，Chirp 识别曲目资源，MP3 解码生成 19,600 个波形峰值。已确认时间线实例启动、播放器读取该 MP3、临时标记发出 `timeline_marker` 信号、离开场景停止播放。试听音量和设备输出延迟待实测。
