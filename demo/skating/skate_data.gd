extends Resource

## 由 export_rig.cjs 从画稿生成。时刻为每个姿态结束的微秒数，长度与帧动画一致。
@export var ends: Dictionary
@export var poses: Dictionary
@export var parts: Dictionary
@export var heads: Array[AtlasTexture]
@export var head_scale: float
@export var wheel_radius: float

# 躯干的根、倾角、颈点、头倾角、朝向、两张转面、轮子相位、蹬地笔触及发芽的位置、转角和宽度。
const BODY := 15
# 每侧的肩、两节手臂角度和长度、髋、膝、轮鞋横坐标、轮底高度、鞋的倾角和朝向。
const SIDE := 14
const STRIDE := BODY + 2 * SIDE
