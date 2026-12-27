# UI 贴图索引

按画面中的元素查找下表。点击文件名可打开游戏使用的 PNG。表中尺寸均为图片的宽 × 高，单位为像素。

## 如何换图

1. 打开对应的 PNG，沿用原画布尺寸和透明边距绘制。按钮图案、外轮廓和投影在同一张图内。
2. 将新图导出为 PNG，覆盖原路径的同名文件。保留旁边的 `.png.import` 文件，Godot 会沿用导入设置。
3. 切回 Godot，等导入完成后按 **F5** 重新运行。检查普通、悬停、按下或展开等状态。不同状态有独立文件，改整套按钮时要一起更新。

例如，改首页中央的播放按钮，先换 `assets/ui/buttons/play_normal.png`。鼠标移上按钮时显示 `play_hover.png`，按下时显示 `play_pressed.png`，曲库为空时显示 `play_disabled.png`。

## 按钮

目录为 [assets/ui/buttons/](../../assets/ui/buttons/)。按钮贴图按界面基准尺寸的 3 倍导出。播放按钮点击范围为 118 × 118。小按钮为 58 × 58，四边各留 2 个逻辑像素容纳阴影和焦点弧线。

| 按钮 | 画布尺寸 | 普通 | 悬停 | 按下或切换后 | 禁用 |
| --- | --- | --- | --- | --- | --- |
| 首页播放 | 354 × 354 | [play_normal.png](../../assets/ui/buttons/play_normal.png) | [play_hover.png](../../assets/ui/buttons/play_hover.png) | [play_pressed.png](../../assets/ui/buttons/play_pressed.png) | [play_disabled.png](../../assets/ui/buttons/play_disabled.png) |
| 左下角歌单 | 186 × 186 | [songs_normal.png](../../assets/ui/buttons/songs_normal.png) | [songs_hover.png](../../assets/ui/buttons/songs_hover.png) | [songs_open.png](../../assets/ui/buttons/songs_open.png) | [songs_disabled.png](../../assets/ui/buttons/songs_disabled.png) |
| 左上角暂停 | 186 × 186 | [pause_normal.png](../../assets/ui/buttons/pause_normal.png) | [pause_hover.png](../../assets/ui/buttons/pause_hover.png) | [resume.png](../../assets/ui/buttons/resume.png) | [pause_disabled.png](../../assets/ui/buttons/pause_disabled.png) |

## 图标和焦点标记

目录为 [assets/ui/icons/](../../assets/ui/icons/)。焦点弧线独立显示，便于用键盘或手柄辨认当前按钮。

| 画面元素 | 文件 | 画布尺寸 |
| --- | --- | --- |
| 播放按钮两侧的弧线 | [focus_large.png](../../assets/ui/icons/focus_large.png) | 354 × 354 |
| 歌单和暂停按钮共用的弧线 | [focus_small.png](../../assets/ui/icons/focus_small.png) | 186 × 186 |
| 歌单刚展开时的勾号 | [song_check.png](../../assets/ui/icons/song_check.png) | 54 × 69 |
| 选曲后再次点按开跑的三角 | [song_play.png](../../assets/ui/icons/song_play.png) | 54 × 69 |

## 歌曲卡片

目录为 [assets/ui/panels/](../../assets/ui/panels/)。卡片四边各预留 12 个贴图像素。歌名、艺人、勾号和播放三角由界面单独显示，请为它们留出空间。

| 画面元素 | 文件 | 画布尺寸 |
| --- | --- | --- |
| 普通浅色卡片 | [song_normal.png](../../assets/ui/panels/song_normal.png) | 486 × 144 |
| 悬停卡片 | [song_hover.png](../../assets/ui/panels/song_hover.png) | 486 × 144 |
| 中间的粉色选中卡片和投影 | [song_selected.png](../../assets/ui/panels/song_selected.png) | 600 × 174 |
| 选中卡片内侧的焦点细框 | [song_focus.png](../../assets/ui/panels/song_focus.png) | 600 × 174 |

## 全屏背景

目录为 [assets/ui/backgrounds/](../../assets/ui/backgrounds/)。两张图均按窗口拉伸铺满。暂停遮罩的透明度直接保存在 PNG 内，换成不透明图片会挡住跑道。

| 画面元素 | 文件 | 画布尺寸 |
| --- | --- | --- |
| 首页及切换关卡时的奶油色底 | [home.png](../../assets/ui/backgrounds/home.png) | 360 × 640 |
| 暂停时的半透明遮罩，约 36% 不透明度 | [pause.png](../../assets/ui/backgrounds/pause.png) | 360 × 640 |

## 分数阶段

[跑道星标](../../demo/skating/stage_hud.gd) 在进度条上方绘制四颗手绘星。金色表示已经过的阶段，粉色大星表示当前阶段，空星表示尚未达到的阶段。右侧文字跟随分数显示目标姿态。轮滑和跳跳杆同属第二阶段，只换文字。升降阶段时星星弹动 250 毫秒。实际扣分在分数下方用红字显示，740 毫秒内淡出。图层不接收输入，动效只读游玩时间。

## 暂停设置与 QTE 提示

[设置场景](../../demo/pause_settings.tscn) 使用 [Godot 自绘图形](../../demo/pause_settings.gd)，复用小按钮的焦点弧线。齿轮放在暂停页右上角，点击区域为 58 × 58。弹窗采用贴纸、胶带和不规则粗黑轮廓，居中显示。开关整行可以点击，开与关同时用颜色、文字和滑钮位置区分。弹窗外的遮罩在抬手时关闭，不能触发底层按钮。

[QTE 提示](../../demo/skating/qte_hint.gd) 绘制在跑道上方留白处。粉色拍点提前 900 毫秒从右侧靠近，中心与圆心重合时为正拍。圆圈亮黄表示进入计分窗口。持续按住时外圈逐渐填满，满 220 毫秒后显示粉色连带和「踩拍松开」。同一拍首次得分时出现薄荷色对勾及星光，长按松手命中时手指图标向上抬起。提示图层不接收输入，保留地面走法与飞行共用的点击区域。判定圈中心固定在距画面顶部 124 个逻辑像素的位置，给飞行中的气球留出空间。调整视觉时保留拍点移动、计分窗口和圆圈半径的对应关系。

## 旧版唱片过场素材

以下 8 张贴图保留在 [assets/effects/](../../assets/effects/) 供后续参考。当前过场只使用上表的 `home.png`。

| 画面元素 | 文件 | 画布尺寸 |
| --- | --- | --- |
| 底层黄色笔刷 | [brush_yellow.png](../../assets/effects/brush_yellow.png) | 1024 × 640 |
| 上层粉色笔刷 | [brush_pink.png](../../assets/effects/brush_pink.png) | 1024 × 640 |
| 唱片、白边和黄色圆心 | [record.png](../../assets/effects/record.png) | 516 × 516 |
| 唱片投影 | [record_shadow.png](../../assets/effects/record_shadow.png) | 516 × 516 |
| 独立旋转的中心播放三角 | [record_play.png](../../assets/effects/record_play.png) | 144 × 144 |
| 两侧音符 | [note.png](../../assets/effects/note.png) | 144 × 144 |
| 四角星和圆点 | [star.png](../../assets/effects/star.png) | 180 × 156 |
| 左右镜像的装饰短线 | [lines.png](../../assets/effects/lines.png) | 204 × 72 |
