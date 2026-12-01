# 警车 / police

楼顶跑酷车流用的警用装甲悬浮载具：黑/白巡逻涂装、车顶可站怪物的方形平台、
车底红色频闪、四个环状悬浮推进器 + 一个明显更大的朝后主推进器。
米制建模，根节点 `scale = 1`，运行时由车流模块整体乘 `Units.U`（1 世界单位 = 0.547 m）。

## 约定与尺寸

| 项 | 值 |
|---|---|
| 根原点 | 可站立甲板顶面中心（`Deck` Marker3D 在 `(0,0,0)`） |
| 前进方向 | 本地 `-Z`（车头/灯条/探照灯在 `z < 0`） |
| `vehicle_kind` | `"police"` |
| `length_m` | 10.0（实测车体合并 AABB 10.28 m：前推杠 `z=-5.19` → 尾喷口 `z=+5.09`） |
| `width_m` | 5.0（车体腰带；甲板平台外伸到 7.04 m，含边梁/护栏 AABB 7.07） |
| `height_m` | 3.0（甲板顶 `y=0` → 推进器环/裙底最低 `y=-3.095`；不含向下火焰） |
| `deck_size_m` | `Vector2(7.0, 4.0)`，平台顶面精确 `y = 0` |
| `cruise_speed_mps` | 20.0 |
| 三角形 | 车体 + 细节 **19,624**；含火焰锥/喷口辉光 **21,048**（预算 10k–30k） |
| 根节点 scale | 1（米制，traffic 负责乘 1.8281536） |

### 甲板平台

- 7.0 × 4.0 m 平板，顶面 `y=0`；四角绑扎环、中央检修盖板、白色
  `POLICE` 字样和白色菱形降落标线。
- 平台边缘一圈黄/黑警示带 + 甲板下方琥珀色轮廓灯条。
- 护栏在**甲板最外缘**（柱/横杆中心距边约 4.5 cm），高 0.36 m，两横杆 + 立柱，
  前后中央留出登车缺口；平台中央 6.9 × 3.9 m 完全无遮挡，可直接用
  `deck_size_m` 生成站立方块。
- 甲板上的细节全部齐平：`POLICE` 字高 8 mm、检修盖板 2.5 cm、绑扎环 2.8 cm、
  角灯 3.5 cm；不会阻挡玩家/敌人落脚。
- 甲板平面以上的最高件是后方旋转警灯罩（0.395 m）和天线（1.9 m），均在平台边缘外。

## 文件

> 统一共享材质重构后，运行时实际加载 `src/vehicles/common/gfx/vehicle_*.gdshader`
> 的 uber shader（`style` uniform 选择车种分支：警车车漆 2、甲板 1、玻璃 2、
> 警灯/火焰/等离子共用 `vehicle_flame` 的 style 2/0/1、车灯 `vehicle_light` style 2）。
> 本目录 `gfx/` 保留原始专用 shader 与 `texgen.gd`；材质参数在
> `police.gd::_build_materials()` 中按 style 配置，构建时由 prepare_game 统一重定位。

```
police.tscn            根 Node3D + Deck(Marker3D, 0,0,0) + Flames(Node3D)
police.gd              程序化建模、材质装配、引擎/警灯/LOD 接口
mesh_kit.gd            硬表面网格累加器（倒角盒、lathe、torus、tube、prism、火焰锥、切线）
preview.tscn           审阅场景（雨夜屋顶 + 湿地 + 霓虹补光 + 自动截图）
preview.gd             机位/环境/灯光/截图（SubViewport 固定 1600×900）
gfx/texgen.gd          运行时生成 256² 可平铺颗粒法线 + 256² 防滑菱形法线
gfx/paint/metal/deck/glass/alert/lamp/flame/plasma.gdshader
                       本车原始专用 shader（共享 uber shader 的 police 分支即由此移植）
src/vehicles/common/gfx/vehicle_*.gdshader
                       运行时实际使用的共享 uber shader（paint style 2、deck 1、glass 2、
                       flame/plasma/alert style 0/1/2、light style 2、stage/rain）
gfx/preview_ground.gdshader / preview_rain.gdshader   预览专用湿地与雨丝
```

## 接口

全部字段为 `@export`，单位米：

```gdscript
vehicle_kind      : String  = "police"
length_m          : float   = 10.0
width_m           : float   = 5.0
height_m          : float   = 3.0
deck_size_m       : Vector2 = Vector2(7.0, 4.0)
cruise_speed_mps  : float   = 20.0
```

方法：

- `set_engine(power: float)`：0..1。同时调节后主推进器与四个环状推进器的
  火焰长度（shader 顶点轴向缩放）、亮度、喷口辉光、尾部 Omni 能量。
- `set_lod(level: int)`：`0` 全细节；`1` 隐藏 `Detail`（护栏、`POLICE` 字、
  天线、螺栓、后视镜、喇叭、雨刷等小件）与两盏前探照灯，并关闭车体投影；
  推进器火焰与警灯保留，远处仍能认出警车。
- `set_alert_color(color: Color)`：改变**车顶灯条、后旋转警灯、车侧警灯条**的颜色。
  默认红色 `Color(1.0, 0.06, 0.03)`；目标车由 traffic 调用
  `set_alert_color(Color(0.10, 0.42, 1.0))` 得到蓝色警灯。
  车底红色频闪是独立材质（`under_a/under_b`），始终红色，不受此调用影响。
- `set_alert(on: bool)`：开/关全部警灯（车顶、车侧、车底）及其洗地 Omni。
- `alert_rate: float`：频闪节奏倍率（默认 1.0，双击/秒级循环）。shader 时间由
  GDScript 每帧写入，节奏可在运行时修改。
- `freeze_alert(t) / resume_alert()`：预览/截图辅助，冻结在某个循环相位，保持
  shader 与洗地灯同步；不影响正常播放。
- `get_alert_pulse() -> float`、`get_triangle_count() -> int`。
- `get_far_mesh() -> Mesh`：返回 `null`（接口允许；远处由 traffic 的 MultiMesh
  远景方案处理）。

子节点：

- `Deck`：`Marker3D`，`(0,0,0)`，甲板顶面中心。
- `Flames`：`Node3D`，四个环状推进器火焰（`RingJets`）+ 尾主推进器火焰
  （`TailJet`）都在其下。
- `Shell` / `Detail` / `Lights`：运行期生成的网格组与灯光组。

无碰撞体：车流模块用平台字典承载玩家/敌人。

## 建模与材质

- **车体**：分层装甲盒体（主装甲舱 + 5 m 宽防擦腰带 + 收窄腰线 + 外扩平台肩部），
  前部倾斜装甲风挡、A 柱、内嵌格栅、前推杠/拖钩、双音喇叭、后视镜、雨刷；
  侧面两扇带窗/把手/铰链/徽章的侧门、六块带螺栓的裙甲、防撞侧杠、侧踏板；
  尾部发动机舱、散热格栅、竖向尾灯、后踏板、牌照灯。
- **警灯**：车顶 6 段 LED 灯条（左右两组反相双闪）+ 两枚可旋转后警灯 +
  车侧灯条 + 四角甲板灯 + 车底两侧长条/腹部横条/中央灯 + 前后车底向下泛光。
  灯罩使用 LED 点阵 + 菲涅尔边缘的 additive shader。
- **推进器**：四个环状悬浮推进器（torus 外壳 + 内导流筒 + 三条支撑 + 等离子内环 +
  双层向下火焰）；尾部一个直径约 1.9 m 的主推进器（lathe 钟形喷口 + 万向环 +
  gimbal 作动杆 + 蓝色喉部辉光 + 3.3 m 双层蓝白/橙红尾焰）。
- **细节**：车顶平台支撑桁架与斜撑、8 根甲板支撑杆、天线 ×3、探照灯 ×2、
  喇叭、绑扎环、检修盖板、警示条、螺栓阵列、电缆、油箱、滑橇。
- **法线贴图**：`gfx/texgen.gd` 运行时生成
  - 256×256 可平铺颗粒法线（9 组整数频率正弦叠加，解析导数 → 切线空间 RGB，mipmap）；
  - 256×256 可平铺防滑菱形法线（45° 交错菱形 + 中心差分 → RGB，mipmap）。
  车漆/金属/甲板/玻璃均使用 `NORMAL_MAP` + `NORMAL_MAP_DEPTH`，并叠加程序板缝、
  拉丝、警示纹与磨损；所有可见表面都是 `ShaderMaterial`，没有任何纯色 StandardMaterial。

## 预览

构建后（`prepare_game.py` 会把源码重定位到 `runtime/levels/rooftop_parkour/...`）：

```bash
cd /dat/projects/gamejam_2612_turn
flock /tmp/opencode/rooftop/build.lock python3 main/tools/prepare_game.py
cd main
DISPLAY=:10 godot --path . \
  runtime/levels/rooftop_parkour/vehicles/police/preview.tscn \
  --resolution 1600x900 -- --no-mouse-capture
```

自动输出 6 张 1600×900 PNG 到 `/tmp/opencode/rooftop/renders/vehicles/police/`：

| 文件 | 内容 |
|---|---|
| `01_front_three_quarter.png` | 3/4 前视（含车顶平台、灯条、侧门 POLICE） |
| `02_side.png` | 侧视（整车轮廓、白色车门、侧警灯、尾焰） |
| `03_rear_three_quarter.png` | 3/4 后视（大尾推、尾灯、后警灯、平台护栏） |
| `04_underbody_thrusters.png` | 底部低机位（四环推进器、车底红色频闪、尾喷口） |
| `05_deck_platform.png` | 平台俯视（7×4 甲板、POLICE、护栏、绑扎环） |
| `06_alert_blue_target.png` | 目标车蓝色警灯验证（车底仍为红色频闪） |

同目录还有 `manifest.json`（每张图的机位、尺寸、三角数）。

`preview.tscn` 自带 `Camera3D`、`WorldEnvironment`、雨夜灯光、湿地、霓虹和雨丝；
所有内容渲染到固定 1600×900 的 `SubViewport`，避免主工程 `stretch` 改变出图尺寸。
源码目录也可用临时工程镜像 `res://rooftop_parkour/src/vehicles/police/` 直接运行；
构建后的重定位路径已单独跑通（见 `REPORT.md`）。
