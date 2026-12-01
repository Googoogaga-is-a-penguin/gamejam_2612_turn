# 高档悬浮轿车 — Vespera class

楼顶跑酷关卡（`rooftop_parkour`）四类车中的 **luxury**。扁四面体、棱角分明的深色车漆，
底部一圈**连续三角环形尾焰**。全部可见表面使用程序化 `ShaderMaterial`，无外部贴图。

源码目录：`main/content/levels/rooftop_parkour/src/vehicles/luxury/`
运行时（构建后）：`res://runtime/levels/rooftop_parkour/vehicles/luxury/`

## 尺寸与接口

| 项 | 值 |
|---|---|
| 根节点 | `Node3D`，脚本 `luxury.gd` |
| 根原点 | 可站立甲板顶面中心；甲板平面 `local y = 0` |
| 前进方向 | `local -Z` |
| 车体尺寸 | 长 **6.78 m**（Z）× 宽 **3.40 m**（X，臀线最宽处）× 高 **1.80 m** |
| 可站甲板 | `deck_size_m = Vector2(4.0, 2.4)`（X×Z），平面 `y=0`，碳纤维板 |
| 车体范围 | `y = 0` 到 `y ≈ -1.80`（尾扩散器/龙骨最低点），火焰再向下动态延伸 |
| `vehicle_kind` | `"luxury"` |
| `cruise_speed_mps` | `22.0` |
| 子节点 | `Deck`（Marker3D，`(0,0,0)`）；`Flames`（Node3D，`(0,-1.66,0)`） |
| 根缩放 | **保持 1.0**。按米建模；由 traffic 模块乘以 `U = Units.to_units(1.0)` |

导出字段（`@export`）：`vehicle_kind`、`length_m`、`width_m`、`height_m`、`deck_size_m`、
`cruise_speed_mps`、`engine_power`。

公开方法：

```gdscript
func set_engine(power: float) -> void   # 0..1，火焰长度/亮度、喷口辉光、侧裙灯
func set_lod(level: int) -> void        # 0=近景；1=关细节/内饰/外焰
func get_triangle_count() -> int        # 统计值（约 9.7k）
func get_far_mesh() -> Mesh             # 返回 null：交给 traffic 用场景实例做远景
```

> 车体本身不含碰撞体。车流/平台按 `deck_size_m` 与 `height_m` 提供平台字典（见
> `design/vehicle_interface.md`）。`Deck` 只用于挂点/调试。

## 造型

- 顶部是一块**窄于车宽**的扁平碳纤维甲板（约 3.0 m 宽），甲板边缘是镀铬倒角；
- 甲板下方的玻璃座舱带向内收，肩线在 `y = -0.865 m` 处外扩到全宽 3.40 m，形成明显
  「宽臀窄顶」的楔形轮廓；
- 下壳体向底部收成**三角形**底面（前尖 `z=-1.95`，后缘 `z=1.95`，半宽 1.36 m），
  三条大平面在车身侧面汇聚成锐利折线 —— 即「扁四面体」的读法；
- 一条连续镀铬腰线沿肩部（`y≈-0.86`）贯整车侧，前部是尖锐的船首式折脊，尾部收成
  boat-tail，尾灯是一条贯穿式红色 LED 带；
- 底部：**连续三角环形喷口**（160 段采样、圆角三角形路径、镀铬外壁/唇口、26 片散热肋、
  内圈等离子喉道）。火焰从整圈喷口向下喷出，不是三个点。

## 材质与着色器

所有车体表面均为 `ShaderMaterial`。法线贴图是**运行时生成**的切空间法线纹理
（`FastNoiseLite` 高度场 → 梯度 → `ImageTexture`），在着色器里按物体空间三向投影采样；
颜色/粗糙度/金属度再叠加程序噪声、板缝、雨滴、磨损等。

| 文件 | 用途 |
|---|---|
| `gfx/luxury_paint.gdshader` | 深色金属漆：闪粉、板缝（车门窗线）、清漆、雨珠、微划痕；细法线 + 闪粉法线双采样 |
| `gfx/luxury_carbon.gdshader` | 甲板 2×2 斜纹碳纤维：程序编织、生成法线、蚀刻边框、中央小徽记 |
| `gfx/luxury_chrome.gdshader` | 镀铬/拉丝饰条：各向异性划痕、污渍、菲涅尔色偏 |
| `gfx/luxury_glass.gdshader` | 茶色玻璃座舱：菲涅尔透明度、Voronoi 雨滴、流痕、生成法线、内透雾 |
| `gfx/luxury_interior.gdshader` | 菱形绗缝皮革、缝线、座舱氛围光 |
| `gfx/luxury_under.gdshader` | 机加工底壳：同心环纹、加强筋、热变色、青色检修线 |
| `gfx/luxury_light.gdshader` | 灯组：blade / LED 点阵 / 分段尾灯 / 氛围灯带，程序图案 + 微呼吸 |
| `gfx/luxury_throat.gdshader` | 三角喷口喉道：连续环形滚动等离子噪声 |
| `gfx/luxury_flame.gdshader` | 火焰帘：物体空间无缝噪声、顶点扰动、三层（core / plume / halo）叠加 |
| `gfx/luxury_sky.gdshader` | 预览用雨夜天空 |
| `gfx/luxury_ground.gdshader` | 预览用湿屋面（积水/涟漪/SSR） |
| `gfx/luxury_softbox.gdshader` | 预览用霓虹柔光板（给黑漆提供反射源） |
| `gfx/luxury_neon.gdshader` | 预览用霓虹管 |
| `gfx/luxury_rain.gdshader` | 预览用雨滴粒子 |
| `gfx/luxury_common.gdshaderinc` | 公共噪声/单元/切空间框架 |

### 三角面数

车体 + 细节 + 火焰合计约 **9 660** 三角面（在 8k–25k 预算内；其中约 6.7k 是三层火焰帘，
车身/细节约 2.9k）。由 `luxury.gd` 在构建时统计，预览 manifest 会写出实际值。

## 预览

`preview.tscn` 自带天空、湿地、霓虹柔光板、雨、灯光和一个固定 1600×900 的 `SubViewport`。
默认渲染 5 张（4 个验收机位 + 1 张 hero）到：

```
/tmp/opencode/rooftop/renders/vehicles/luxury/
  3q_front.png        3/4 前视
  side.png            正侧视
  3q_rear.png         3/4 后视（尾灯/尾扩散器）
  underside_ring.png  底部推进器视角（三角环/火焰）
  hero.png            额外高机位
  manifest.json       尺寸、三角数、机位
```

从构建后的主工程运行：

```bash
cd /dat/projects/gamejam_2612_turn
DISPLAY=:10 godot --path main \
  res://runtime/levels/rooftop_parkour/vehicles/luxury/preview.tscn \
  -- --no-mouse-capture
```

可选参数：

```
--preview-out=<dir>     输出目录
--preview-engine=0.8    引擎功率 0..1（默认 0.78）
--preview-only=side     只渲染单个机位
--preview-clay          粘土材质（形体自检，忽略材质）
--preview-no-flames     隐藏火焰
--preview-no-lamps      隐藏灯组
--preview-flame-debug   火焰噪声可视化
```

构建：

```bash
cd /dat/projects/gamejam_2612_turn
flock /tmp/opencode/rooftop/build.lock python3 main/tools/prepare_game.py
```

## 集成注意

- 本车**不修改根 scale**；traffic 负责 ×`U`。平台高度/甲板尺寸都以米提供。
- 火焰是加法混合（`blend_add`），不写深度；与雨/其它透明物体的排序由渲染层处理。
- LOD1 会隐藏 `Details`、`Interior` 与外层 halo 火焰，并关闭车体投影；三角环/主火焰保留。
- `set_engine(0)` 仍保留一小段辉光（约 26% 长度），不会完全熄灭。
- 着色器参数在 `luxury.gd::_make_materials()` 集中调；预览曝光/霓虹是独立的 stage，
  关卡内由 fx 模块的环境决定，必要时只调 `set_engine` 与材质参数即可。
- `get_far_mesh()` 返回 `null`。若车流需要 MultiMesh 远景，可直接实例化 `luxury.tscn`
  并 `set_lod(1)`，或由 traffic 决定合并策略。

## 截图

见 `PREVIEW_REPORT.md` 和 `/tmp/opencode/rooftop/renders/vehicles/luxury/`。
