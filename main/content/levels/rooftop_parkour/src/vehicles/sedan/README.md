# 普通悬浮轿车 / sedan

楼顶跑酷车流用的普通悬浮轿车。胶囊形 loft 车身 + 四角推进器，米制建模、
根节点 scale = 1。运行时由车流模块整体乘 `Units.U`（1 单位 = 0.547 m）。

## 约定与尺寸

| 项 | 值 |
|---|---|
| 根原点 | 甲板顶面中心（`Deck` Marker3D 在 `(0,0,0)`） |
| 前进方向 | 本地 `-Z` |
| `vehicle_kind` | `"sedan"` |
| `length_m` | 6.2（网格 Z 约 6.23，含尾灯凸出） |
| `width_m` | 3.0（网格 X 约 3.04，含推进器环） |
| `height_m` | 2.2（甲板顶到喷口底约 2.17） |
| `deck_size_m` | `Vector2(3.0, 2.2)`，甲板面就是本地 `y = 0` |
| `cruise_speed_mps` | 18.0 |
| 三角形 | 车身 21,610；含 12 层火焰锥 + 喷口辉光共 23,418 |

车体全部在 `y < 0`；`Detail` 节点内的小件（天线、后视镜、绑扎环、引擎盖
格栅条、侧灯、气压撑杆等）在 LOD1 整体关闭。

## 文件

```
sedan.tscn            根 Node3D + Deck(Marker3D) + Flames(Node3D)
sedan.gd              程序化建模、材质装配、火焰/LOD/引擎接口
sedan_mesh_kit.gd     SurfaceTool 图元：loft / lathe / torus / tube / grid ...
sedan_materials.gd    运行时法线/细节贴图 + 全部 ShaderMaterial 工厂
preview.tscn          审阅场景（暗色雨夜湿地 + 霓虹补光 + 自动截图）
preview.gd            机位/环境/灯光/截图
gfx/sedan_paint.gdshader   车漆：清漆、金属片、程序板缝、雨膜、磨损
gfx/sedan_metal.gdshader   拉丝/机加工金属、划痕、氧化、板缝
gfx/sedan_deck.gdshader    甲板防滑菱形纹、积水、磨损、边线
gfx/sedan_glass.gdshader   座舱玻璃、菲涅尔、雨滴、内舱冷光
gfx/sedan_light.gdshader   前灯/尾灯/侧灯 LED 材质（unshaded HDR）
gfx/sedan_flame.gdshader   橙红推进焰：内芯/中层/外焰 + 激波 + 闪烁
gfx/sedan_glow.gdshader    底部悬浮光/喷口辉光（additive）
gfx/sedan_stage.gdshader   预览湿地（含雨滴涟漪）
gfx/sedan_rain.gdshader    预览雨丝 quad
```

## 接口

必须字段全部是 `@export`，数值单位为米：

```gdscript
vehicle_kind      : String  = "sedan"
length_m          : float   = 6.2
width_m           : float   = 3.0
height_m          : float   = 2.2
deck_size_m       : Vector2 = Vector2(3.0, 2.2)
cruise_speed_mps  : float   = 18.0
```

方法：

- `set_engine(power: float)`：0..1。平滑改变三层火焰的长度/宽度、材质
  `power/intensity`、四盏喷口 Omni 和底部悬浮 Spot/Omni 的亮度；`0` 时火焰完全隐藏。
- `set_lod(level: int)`：`0` 全细节；`1` 关闭 `Detail`、外/中层火焰、4 盏喷口灯、
  悬浮灯和车身投影。
- `get_far_mesh() -> Mesh`：返回车漆壳体 mesh（可选，供远处 MultiMesh 方案）。
- `get_triangle_count() -> int`：车身（不含火焰实例）三角形数。

子节点：

- `Deck`：`Marker3D`，`(0, 0, 0)`，甲板顶面中心。
- `Flames`：`Node3D`，12 个 `Flame_*` 网格 + 4 个喷口辉光 + 4 盏灯都在其下。

无碰撞体：车流模块用平台字典承载玩家/敌人。

## 建模与材质

- **车身**：17 个截面站（z, 半宽, 上缘, 下缘）Catmull-Rom 插值成 38 环 ×
  36 段超椭圆截面，法线/切线由 `SurfaceTool` 生成；艏艉封口。连续曲面 + 圆角，
  不是盒子拼装。车漆着色器按车体局部坐标切出腰带线、机盖线、尾箱线、前后门缝、
  下裙线，并混合程序清漆/金属片/底漆磨损/雨水流痕。
- **甲板**：3.0 × 2.2 m 圆角板，顶面精确 `y=0`；菱形防滑纹、边线、绑扎环、
  六角螺栓、四角琥珀定位灯、镀铬包边和四根斜撑。甲板侧面为深色金属裙边。
- **座舱**：环绕式玻璃带（前风挡 / 左右侧窗 / 后窗）+ 内凹黑色密封带 +
  金属窗框 + A/B/C 柱；玻璃内有微弱仪表冷光。玻璃在半透明层上叠雨滴和流水条纹。
- **推进器**：四个角各一枚两级 lathe 短舱；带
  - 镀铬喷口环（torus）与上/中段环箍，
  - 8 片径向散热鳍、短舱外挂整流罩、两根回连机腹的撑杆，
  - 3 根交叉镀铬格栅条（喷口内）、深色喉板、中心锥、additive 喉部辉光。
  火焰由 3 个嵌套锥（内芯/中层/外焰）组成，橙红色，含轴向激波、多频闪烁和
  随时间推移的湍流边缘；每个推进器有独立 seed 和相位。
- **灯**：横贯车头的 LED 光刃 + 两个投影式前灯、贯穿式尾灯 + 端灯 + 刹车副灯、
  前后琥珀/红色侧标灯、甲板角灯、天线顶灯、底部两条青色悬浮光带。
- **法线/细节贴图**：`sedan_materials.gd` 在运行时生成
  - 128×128 可平铺切线空间法线贴图（周期 fbm 高度场 → 中心差分 → RGB 法线，
    mipmap + 各向异性过滤）；
  - 128×128 可平铺灰度细节图（漆片/粗糙度/污渍变化）。
  车漆、金属、甲板、玻璃、预览湿地都用 `NORMAL_MAP` / `NORMAL_MAP_DEPTH` 接这张
  法线贴图并叠加程序凹凸，不是纯色 StandardMaterial。所有可见车表材质均为
  `ShaderMaterial`。

## 预览

构建后直接跑：

```bash
cd /dat/projects/gamejam_2612_turn/main
DISPLAY=:10 godot --path . \
  runtime/levels/rooftop_parkour/vehicles/sedan/preview.tscn \
  -- --no-mouse-capture
```

（上面的 `runtime/...` 是 prepare_game 重定位后的构建产物位置；源码里的引用一律是
`res://rooftop_parkour/src/vehicles/sedan/...`。）

会自动输出 1600×900 到
`/tmp/opencode/rooftop/renders/vehicles/sedan/`：
`front34.png`、`side.png`、`rear34.png`、`bottom.png`、
`thruster_detail.png`（额外）、`engine_full.png`、`lod1.png`（接口验证）。

预览场景自带 Camera3D、WorldEnvironment、雨夜灯光、湿地面、霓虹灯管和雨丝；
设置环境变量 `SEDAN_PREVIEW_HOLD=1` 可只打开窗口、不自动截图退出。

源码目录本身也可用临时工程镜像 `res://rooftop_parkour/src/vehicles/sedan/`
直接运行（本轮审查就是这么渲染的，构建后的重定位路径也已单独验证）。
