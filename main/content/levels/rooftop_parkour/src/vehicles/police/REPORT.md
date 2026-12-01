# police 交付报告

日期：2026-12-01 · 分支 `feat/rooftop-parkour`
目录：`main/content/levels/rooftop_parkour/src/vehicles/police/`
构建产物：`main/runtime/levels/rooftop_parkour/vehicles/police/`

## 1. 尺寸与甲板

| 项 | 设计值 | 实测 |
|---|---|---|
| 长（Z） | 10.0 m | 10.28 m（车体+细节 AABB：前推杠 `z=-5.19` → 尾喷口 `z=+5.09`） |
| 宽（X） | 5.0 m（车体） | 5.00 m 腰带；甲板外伸到 **7.04 m**；AABB 7.065 m |
| 高（甲板顶 → 车底） | 3.0 m | 3.095 m（`y=0` → 推进器环/滑橇最低 `y=-3.095`；不含向下火焰） |
| 可站甲板 | `Vector2(7.0, 4.0)` | 顶面精确 `y=0`，中心 `(0,0,0)`，`Deck` Marker3D 在原点 |
| 根节点 | `Node3D`，scale = 1 | 米制；traffic 设置 `scale = 1.8281536` |
| 甲板以上最高 | — | 后旋转警灯罩 `y=0.395`；天线尖 `y=1.901`（均在平台边缘外） |

平台可站立测试：甲板矩形 7×4 m 内没有高于 3.5 cm 的凸起；护栏位于最外缘
（约 4.5 cm 边框内），高 0.36 m，前后中央留登车缺口；平台中央完全空出。

车头/灯条/探照灯在 `z<0`；尾部主推进器在 `z=+5.0` 附近；四个环状推进器
位于 `x=±1.72, z=±2.45, y=-2.70`。

## 2. 三角形

| 组 | 三角形 |
|---|---|
| `Shell`（车体/装甲/甲板/玻璃/警灯/环等离子/喷口辉光） | 12,956 |
| `Detail`（护栏、POLICE 字、天线、螺栓、后视镜、喇叭、雨刷等） | 6,668 |
| 小计（`get_triangle_count()`，含 Detail） | **19,624** |
| 火焰锥 4×环 + 尾推（2 层） | 1,424 |
| 可见总计 | **21,048** |

预算 10k–30k，满足。LOD1 隐藏 Detail 后约 12,956 + 1,424 = 14,380 tris。

## 3. 材质 / 法线

所有可见表面都是 `ShaderMaterial`（自检 24 个 surface，0 个非 ShaderMaterial）。
统一共享材质重构后，运行时加载 `src/vehicles/common/gfx/vehicle_*.gdshader` 的
uber shader（`style` 选择警车分支），本目录 `gfx/` 保留原始专用版本；下表按
有效分支列出：

| 材质 | 用途 | 关键点 |
|---|---|---|
| `vehicle_paint` style 2 | 黑/白巡逻涂装、平台肩部 | 双色分割、金色腰带、程序板缝、雨痕、磨损、清漆、法线贴图 |
| `vehicle_paint` style 2（全白参数） | 白色车门/甲板 POLICE 字 | 全白漆面 + 较低磨损，和黑色车体形成警车涂装 |
| `vehicle_metal` | 装甲/机加工钢/橡胶 | 拉丝、氧化、油污、局部抛光、法线贴图 |
| `vehicle_deck` style 1 | 7×4 甲板 | 防滑钢板、黄黑警示边、白色标线与菱形降落标、积水、防滑法线贴图 |
| `vehicle_glass` style 2 | 倾斜风挡/侧窗 | 深色装甲夹层、雨膜、强镜面反射、法线贴图 |
| `vehicle_flame` style 2 | 车顶灯条/后警灯/侧灯 | LED 点阵、双闪时序、颜色/相位/开关 uniform、additive |
| `vehicle_flame` style 2（固定红） | 车底两侧/腹部红色频闪 | 固定红色、独立相位，目标车变蓝时仍保持红色 |
| `vehicle_light` style 2 | 前灯、尾灯、侧标、探照灯、喷口辉光 | unshaded HDR、泛光 |
| `vehicle_flame` style 0 | 尾推/环推双层火焰 | 湍流侵蚀、轴向顶点缩放（`flow_len`）、内外两层色 |
| `vehicle_flame` style 1 | 环状推进器等离子环 | 旋转能量带 + 闪烁 |

法线来源：`gfx/texgen.gd` 运行时生成

- **256×256 可平铺颗粒法线**：9 组整数频率正弦叠加，解析导数 → 切线空间 RGB，
  生成 mipmap（车漆/金属/玻璃使用）；
- **256×256 可平铺防滑菱形法线**：45° 交错菱形高度场 + 中心差分 → RGB，mipmap
  （甲板使用）。

每辆车的材质在 `_ready()` 里构建一次；法线纹理由静态缓存跨实例共享。

## 4. 接口自检（headless 实际输出）

```
kind=police L=10.0 W=5.0 H=3.0 deck=(7.0, 4.0) cruise=20.0
Deck=Deck:<Marker3D> type=Marker3D pos=(0.0, 0.0, 0.0)
Flames children=2
tris=19624
surfaces=24 non_shader=0
lod1 detail_visible=false
lod0 detail_visible=true
engine .1 flow_len=0.19 power=0.1
engine 1  flow_len=1.0 power=1.0
alert color=(0.1, 0.4, 1.0, 1.0) under=(1.0, 0.045, 0.02, 1.0)
alert_on alert_a=0.0 under_a=0.0
shell aabb min=(-3.5325, -3.094986, -5.19) max=(3.5325, 0.395, 5.090001) size=(7.065, 3.489986, 10.28)
```

（AABB 一行只统计甲板以上 0.395 m 的警灯罩，不含天线；全车 AABB 高度 4.996 m。）

## 5. 预览与截图

构建后运行（已实测，主工程 autoload 正常加载）：

```bash
cd /dat/projects/gamejam_2612_turn
flock /tmp/opencode/rooftop/build.lock python3 main/tools/prepare_game.py
cd main
DISPLAY=:10 godot --path . \
  runtime/levels/rooftop_parkour/vehicles/police/preview.tscn \
  --resolution 1600x900 -- --no-mouse-capture
```

输出目录 `/tmp/opencode/rooftop/renders/vehicles/police/`，均为 **1600×900 PNG**：

| 截图 | 检查内容 | 结论 |
|---|---|---|
| `01_front_three_quarter.png` | 车头、灯条、平台、侧门 POLICE、探照灯 | 通过 |
| `02_side.png` | 10 m 轮廓、白门黑车身、侧警灯、尾焰 | 通过 |
| `03_rear_three_quarter.png` | 大尾推、尾灯、后警灯、甲板护栏 | 通过 |
| `04_underbody_thrusters.png` | 四个环状推进器、车底红色频闪、喷口 | 通过 |
| `05_deck_platform.png` | 7×4 平台、POLICE、警示边、护栏、绑扎环 | 通过 |
| `06_alert_blue_target.png` | `set_alert_color` 蓝色警灯；车底仍红 | 通过 |

`manifest.json` 记录了每张图的机位、尺寸、三角数。

## 6. 已验证 / 已知限制

已验证：

- `prepare_game.py` 构建成功（本轮最后一次 812 resources），源码引用全部为
  `res://rooftop_parkour/src/vehicles/police/...`，源码内没有构建产物路径字面量，
  也没有注册全局类名。
- 从构建产物 `runtime/levels/rooftop_parkour/vehicles/police/preview.tscn` 渲染成功，
  6 张图均为 1600×900；逐张 read 检查过形体、平台、红灯、尾推。
- headless 接口测试：字段、Deck/Flames、LOD、engine、alert 颜色/开关全部符合。
- 24 个 mesh surface 全部为 `ShaderMaterial`。

限制/说明：

- 火焰为风格化双层锥体（顶点长度节流 + 湍流侵蚀），不是粒子；LOD1 仍保留。
- `get_far_mesh()` 返回 `null`，远景 MultiMesh 由 traffic 自行处理（接口允许）。
- 无碰撞体；平台站立由 traffic 的 `get_ride_platforms()` 字典负责。
- 车顶/车门 `POLICE` 为 3×5 几何块字（避免引入字体纹理），近看是块状字标。
- 车底频闪固定红色，符合“普通警车红灯 / 目标车蓝灯”的分工：目标车变蓝时
  车底仍保留红色危险频闪。
