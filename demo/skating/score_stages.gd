extends RefCounted

## 同一阶段可有两种移动方式。只根据当前净分选档，升降使用相同的分界。
const Mode := preload("res://demo/xiaopai.gd").Mode
const THRESHOLDS := [0, 2400, 5600, 9600, 16000]
const STAGES := [1, 2, 2, 3, 4]
const MODES := [Mode.SKIP, Mode.SKATES, Mode.POGO, Mode.SCOOTER, Mode.BALLOON]
const CAPTIONS := ["步行", "轮滑", "跳跳杆", "骑车", "气球"]


static func band(score: int) -> int:
	return maxi(0, THRESHOLDS.bsearch(score, false) - 1)
