# sedan 交付报告

日期：2026-11-30 · 分支 `feat/rooftop-parkour`
目录：`main/content/levels/rooftop_parkour/src/vehicles/sedan/`

## 1. 尺寸与甲板

| 项 | 设计值 | 实测（车体 mesh 合并 AABB） |
|---|---|---|
| 长（Z） | 6.2 m | 6.229 m（含尾灯/车头灯罩凸出；主壳体 6.16） |
| 宽（X） | 3.0 m | 3.040 m（含推进器喷口环） |
| 高（甲板顶→车底） | 2.2 m | 2.184 m（甲板面 y=0，喷口环最低 y=-2.168） |
| 可站甲板 | `Vector2(3.0, 2.2)` | 顶面精确 `y = 0`，中心 `(0,0,0)` |
| 根节点 | `Node3D`，scale = 1 | 米制；由 traffic 乘 U=1.8281536 |

甲板是把甲板顶面放在根原点的独立圆角板，顶面 `y=0`，边缘包边只高出 0.006 m；
车流平台字典可直接用 `deck_size_m` 生成站立方块。

前进方向 `-Z`：前灯/前风挡在 `z < 0`，尾灯/后窗在 `z > 0`。

## 2. 三角形

- 车身程序网格（`get_triangle_count()`）：**21,610 tris**
- 含 12 个火焰锥实例 + 4 个喷口辉光盘的可见三角形：**23,418 tris**
- 预算 8k–25k，满足；主材质 draw call 约 16（Body 10 个 Mesh + Detail 6 个 +
  火焰/辉光实例）。

## 3. 材质 / 法线

所有可见车表均为 `ShaderMaterial`，没有 StandardMaterial3D：

| 材质 | 用途 | 关键做法 |
|---|---|---|
| `sedan_paint.gdshader` | 车漆 | 程序车体坐标板缝（腰带/机盖/尾箱/门/下裙）、清漆（CLEARCOAT）、金属片、底漆磨损、雨水流痕、程序粗糙度；法线贴图 + 宏微观凹凸 |
| `sedan_metal.gdshader` | 推进器/窗框/格栅/底盘 | 局部坐标板缝、拉丝纹、车削环纹、划痕、氧化污渍、边缘磨亮 |
| `sedan_deck.gdshader` | 甲板 | 菱形防滑纹、板缝、积水和湿反光、磨损、甲板边线；法线贴图 |
| `sedan_glass.gdshader` | 座舱 | 菲涅尔、深色夹层、程序雨滴凸起、流水条纹、内舱冷光；法线贴图 |
| `sedan_light.gdshader` | 前灯/尾灯/侧灯 | unshaded HDR LED 条纹、镜头渐晕、bloom |
| `sedan_flame.gdshader` | 推进焰 | 3 层（内芯/中层/外焰）、激波钻石、轴向湍流、多频闪烁、撕裂边缘；additive、无深度写入 |
| `sedan_glow.gdshader` | 底部悬浮光/喷口辉光 | 径向渐变 + 滚动噪声 additive |
| `sedan_stage.gdshader` | 预览湿地 | 沥青颗粒、积水、雨滴涟漪、湿润 SSR |
| `sedan_rain.gdshader` | 预览雨丝 | additive 竖向渐变 quad |

法线来源（`sedan_materials.gd`）：运行时生成 128×128 **可平铺切线空间法线贴图**，
周期 fbm 高度场（4/9/19 周期叠加）→ 中心差分 → RGB 编码 + mipmap + 各向异性过滤；
另生成 128×128 细节灰度图驱动漆片/粗糙度/污渍。各着色器用 `NORMAL_MAP` +
`NORMAL_MAP_DEPTH` 叠加几何法线，并叠加程序板缝/拉丝/防滑纹凹凸。

近距离 10 m 内可见：连续曲面倒角、窗框、门缝、机盖/尾箱格栅、镀铬腰线、
侧标灯、后视镜、天线、甲板绑扎环/螺栓、推进器环箍、格栅条与三层火焰。

## 4. 接口自检（实际运行输出）

```
kind=sedan L=6.2 W=3.0 H=2.2 deck=(3.0, 2.2) cruise=18.0
Deck=Marker3D y=0.0
Flames children=20 flame_meshes=12
engine=0 visible_flames=0
engine=1 max_flame_len=1.3916
lod1 detail_visible=false
lod0 detail_visible=true
far_mesh=ArrayMesh tris=21610
```

另有两张接口验证图：`engine_full.png`（engine=1.0）与 `lod1.png`（LOD1）。

## 5. 截图（1600×900，均为实机 DISPLAY=:10 / GTX 1650 / Forward+ 渲染）

- `/tmp/opencode/rooftop/renders/vehicles/sedan/front34.png` — 3/4 前视
- `/tmp/opencode/rooftop/renders/vehicles/sedan/side.png` — 侧视
- `/tmp/opencode/rooftop/renders/vehicles/sedan/rear34.png` — 3/4 后视（尾灯/甲板/推进器）
- `/tmp/opencode/rooftop/renders/vehicles/sedan/bottom.png` — 底部四喷口 + 悬浮光
- `/tmp/opencode/rooftop/renders/vehicles/sedan/thruster_detail.png` — 推进器近景
- `/tmp/opencode/rooftop/renders/vehicles/sedan/engine_full.png` — 满推力
- `/tmp/opencode/rooftop/renders/vehicles/sedan/lod1.png` — 远景 LOD
- `/tmp/opencode/rooftop/renders/vehicles/sedan/preview_measure.txt` — 自动测量

已逐张读图确认：不是黑屏/纯色；车漆有清漆反射、甲板防滑纹与边线、玻璃带窗框、
四角推进器带环/格栅/喷口、三层橙红火焰、前/尾/侧灯、天线、底部青蓝悬浮光；
湿地面可见霓虹反射、雨滴涟漪和雨丝。

## 6. 构建 / 路径验证

- 源码内部引用统一用 `res://rooftop_parkour/src/vehicles/sedan/...`；
  `prepare_game.py` 对 room 模块会重定位到
  `runtime/levels/rooftop_parkour/vehicles/sedan/...`（Godot 运行时解析为项目内路径）。
- 已用 prepare_game 的 `content_path` + `relocate_resources` 对本目录全部文件做
  重定位检查：**全部解析成功，无 Unresolved resource**。
- 整包构建已成功：
  `flock /tmp/opencode/rooftop/build.lock python3 main/tools/prepare_game.py`
  → `Prepared 11 scene modules`（资源总量随其它模块变化）。
- 构建产物 `main/runtime/levels/rooftop_parkour/vehicles/sedan/` 已实跑：
  `cd main && DISPLAY=:10 godot --path . runtime/levels/rooftop_parkour/vehicles/sedan/preview.tscn -- --no-mouse-capture`
  输出 1600×900 的 5 张审阅图，接口数据正常。

## 7. 已知取舍

- 无碰撞体（按接口要求，车流用平台字典）。
- LOD1 只保留车漆/金属/甲板/玻璃/核心火焰和灯条；天线、后视镜、绑扎环、
  格栅条、侧小灯、底板灯带等小件关闭。
- 车灯为 emissive + bloom（不逐车加 SpotLight，控制车流灯光开销）；推进器
  每车 4 盏短距 Omni + 1 盏悬浮 Omni + 1 盏悬浮 Spot，LOD1 全关。
