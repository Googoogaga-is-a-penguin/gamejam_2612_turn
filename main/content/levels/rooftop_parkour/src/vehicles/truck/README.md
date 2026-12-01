# 大货车 / truck

楼顶跑酷车流用的大型悬浮工程货车。米制建模，根节点 `scale = 1`；运行时由车流模块整体乘 `Units.U`（1 世界单位 = 0.547 m）。主体是 16 m 长的重载平板甲板（货箱顶面）+ 前端 cab-over 驾驶舱 + 尾部两台**外挂**圆筒推进器。

## 约定与尺寸

| 项 | 值 |
|---|---|
| 根原点 | 可站立甲板顶面中心（`Deck` Marker3D 在 `(0,0,0)`） |
| 前进方向 | 本地 `-Z`（驾驶舱/前灯在 `z < 0`） |
| `vehicle_kind` | `"truck"` |
| `length_m` | 19.2（实测 AABB 19.205：前保险杠拖钩 `z=-9.75` → 推进器尾缘 `z=+9.455`；主车体 18.9） |
| `width_m` | 8.9（货箱/甲板外壳 7.9；尾部外挂推进器+螺栓为最宽的 8.86） |
| `height_m` | 5.8（甲板顶 `y=0` → 喷口壳底 `y=-5.73`；不含火焰） |
| `deck_size_m` | `Vector2(16.0, 7.0)`，甲板面精确 `y=0`，板厚 0.32 |
| `cruise_speed_mps` | 14.0 |
| 三角形 | **39,336**（主网格 22,720 + 细节 15,352 + 火焰 1,264），预算 15k–40k |
| 绘制分组 | LOD0 20 个主 MeshInstance + 10 个细节组 + 2×3 火焰网格；LOD1 隐藏 10 个细节组和 2 盏前灯 |

关键分段：

| 部件 | 范围（本地坐标，m） |
|---|---|
| 甲板 | X `±3.5`，Z `±8.0`，顶面 `y=0` |
| 货箱 | Z `-8.0 … +6.2`，Y `-4.35 … -0.32` |
| 驾驶舱 | Z `-9.43 … -7.98`，Y `-5.1 … -1.2`，宽 6.6 |
| 尾部推进器 ×2 | 中心 `(±2.9, -1.05, +8.0)`；外壳半径 1.42（热罩箍 1.455），总长 4.2 m + 喷口 0.53 m |
| 推进器上缘 → 甲板底面 | 0.73 m 垂直净空（独立挂架跨接） |
| 推进器前缘 → 货箱尾门 | 0.35 m 纵向净空 |

外壳与推进器是分离的两套几何：甲板/货箱本体在 `x∈[-3.8, 3.8]`，圆筒在 `x≈±2.9` 但完全悬在甲板底下、尾部之后，通过每台 2 根斜撑 + 1 根 A 臂 + 1 根对角拉杆 + 液压杆连接；从侧面、后视和底部都能看到两者之间的空隙。

## 文件

```
truck.tscn            根 Node3D + Deck(Marker3D, 0,0,0) + Flames(Node3D)
truck.gd              接口、引擎/LOD、火焰脉冲、构建入口
truck_build.gd        程序化建模（甲板/货箱/驾驶舱/底盘/尾架/推进器/火焰/灯）
mesh_kit.gd           硬表面网格累加器：倒角盒、lathe、圆筒、管道、环、球、funnel、切线
surface_normal.gd     256×256 可平铺法线贴图（运行时生成）
preview.tscn          审阅场景（自带 SubViewport / 环境 / 灯 / 相机 / 截图）
preview.gd            4 个主视 + 3 个验证视、雨、霓虹、湿地
gfx/truck_paint.gdshader     车漆/甲板防滑纹/危险条纹/橡胶（pattern 0..3）
gfx/truck_metal.gdshader     裸金属/拉丝/铸造/焊道/热变色/锈/油污
gfx/truck_glass.gdshader     驾驶舱玻璃：深色反射、雨珠、灰尘、内舱冷光
gfx/truck_emissive.gdshader  灯罩/示廓灯/状态环（unshaded HDR、可闪烁）
gfx/truck_flame.gdshader     三层加色火焰：湍流/激波/顶点撕裂/多频闪烁
gfx/truck_rain.gdshader      预览雨丝（加色 quad）
gfx/truck_lib.gdshaderinc    程序噪声/板缝/流痕/凹凸公共函数
```

## 接口

```gdscript
@export var vehicle_kind := "truck"
@export var length_m := 19.2
@export var width_m := 8.9
@export var height_m := 5.8
@export var deck_size_m := Vector2(16.0, 7.0)
@export var cruise_speed_mps := 14.0
@export var engine_power := 0.7
```

- `set_engine(power: float)`：0..1。线性改变三层火焰的 `power`（亮度）、火焰根 `scale.y`（0.55…1.45）和两台喷口 Omni 的能量；`_process` 里叠加 11/23.7 Hz 的呼吸脉冲。
- `set_lod(level: int)`：0 = 全细节；1 = 隐藏 10 个细节 MeshInstance 组（螺栓、管线、梯子、天线细杆、D 环、舱口附件、格栅叶片等）并关闭 2 盏前灯 SpotLight；主轮廓和火焰保持。
- `get_triangle_count()` / `get_tri_count()`、`get_lod()`、`get_engine()`、`get_deck()`、`get_flames()`。
- 子节点：`Deck`（Marker3D，`(0,0,0)`）、`Flames`（Node3D，下面两个 FlameL/FlameR，各 3 层网格）；另有 2 盏 `PodGlow*` Omni 和 2 盏 `Headlight*` SpotLight。
- 无碰撞体：车流用平台字典；甲板平台尺寸直接取 `deck_size_m`。

## 建模与材质

- **甲板**：16×7 承重板，顶面 `y=0`。22 条横向防滑肋、中央防滑走道、4 条横向绑带 + 棘轮、两侧系留轨 + 9 个立柱/D 环、4 个角件、1.1×1.0 m 检修舱口、2 个低矮通风口、后部危险条纹、尾部红色刹车灯条；左侧后角天线（2.45 m 桅杆 + 3 根横撑 + 碟形座 + 红色顶灯）；两侧各 8 个琥珀示廓灯 + 尾部红色 + 前缘白色。
- **货箱**：左右各 8 块带真实缝隙的外板 + 9 根竖向加强筋，上下纵梁、中横梁、两组检修舱门、后部散热百叶、外露铜/钢管 + 管卡 + 阀门手轮、外挂发电机箱、后视梯（8 级 + 护圈）、后双开门 + 3 组锁杆/铰链、红色尾灯 + 琥珀侧标、底部琥珀/锈蚀装饰条。尾部货箱门与甲板边缘之间露出推进器挂架。
- **驾驶舱**：6.6×3.9×1.45 m cab-over；倾斜前风挡（玻璃 + 深色窗框 + 雨刷）、侧窗、门缝/把手、后视镜（带玻璃镜面）、两级踏步、9 片格栅、双头灯（灯罩 + 镀铬圈 + 发光镜片）、保险杠/拖钩/底部滑板、车顶导流罩连接甲板前缘、两侧和车顶示廓灯；2 盏真实 SpotLight 前灯（LOD1 关闭）。
- **底盘**：2 根纵梁 + 7 根横梁、2 个燃料罐（带箍带）、2 个蓄能球、滑板、底部两条青白色悬浮灯带（自发光几何，不额外占灯）。
- **外挂推进器**：lathe 圆筒壳 + 3 道热罩箍 + 6 根纵向肋 + 外侧检修板；顶部进气盘 + 14 片涡轮叶片 + 中心锥 + 2 圈格栅环；肩部万向环 + 4 个耳轴；底部喷口壳、喉部、3 圈格栅环 + 12 片径向叶片、发光热核、喷口唇环、10 片外置散热鳍；侧面 2 个琥珀状态灯。挂架：每台 2 根斜撑、1 根 A 臂、1 根对角拉杆 + 花篮螺栓、1 根液压杆、2 根波纹/铜管线。
- **火焰**：每台 3 层漏斗网格（外焰 3.9 m / 中层 2.7 m / 内芯 2.0 m），加色混合、无深度写入；shader 内有顶点噪声摆动、轴向激波、径向湍流、撕裂边缘、多频闪烁；`set_engine` 改变长度/亮度/喷口灯。火焰父节点 `Flames`。

**法线/材质**：`surface_normal.gd` 运行时生成 256×256 可平铺切线空间法线贴图（滚动钢纹 + 锤痕 + 铆钉 + 板缝沟槽，mipmap），`truck_paint` / `truck_metal` / `truck_glass` 通过 `NORMAL_MAP` + `NORMAL_MAP_DEPTH` 使用，并叠加各自的程序凹凸（板缝、漆片、焊道、拉丝、雨珠）。所有可见车表（含灯罩、火焰、玻璃、橡胶）都是 `ShaderMaterial`，没有 StandardMaterial3D，没有纯色面。

近景 10 m 内可见：货箱板缝/加强筋/铆钉、外露管线、梯子、天线、示廓灯、后门锁杆、推进器热罩箍/涡轮叶片/喷口格栅/散热鳍、三层火焰和湿金属高光。

## 预览

构建后直接运行（预览场景自带 SubViewport 1600×900、世界环境、灯光、雨、湿地、霓虹和截图逻辑）：

```bash
cd /dat/projects/gamejam_2612_turn/main
DISPLAY=:10 godot --path . \
  runtime/levels/rooftop_parkour/vehicles/truck/preview.tscn \
  -- --no-mouse-capture
```

输出到 `/tmp/opencode/rooftop/renders/vehicles/truck/`：

- `01_three_quarter.png` — 3/4 前视
- `02_side.png` — 侧视
- `03_rear.png` — 3/4 后视（两台推进器 + 挂架 + 尾门）
- `04_thrusters.png` — 底部推进器视角（喷口/格栅/火焰）
- `05_engine_full.png` — `set_engine(1.0)` 验证
- `06_lod1.png` — `set_lod(1)` 验证（细节组/前灯关闭）
- `07_nozzle_detail.png` — 喷口/热罩/火焰近景

`preview.gd` 也接受 `--preview-out=<dir>`、`--preview-size=WxH`、`--preview-hold`。源码里的引用一律是 `res://rooftop_parkour/src/vehicles/truck/...`，构建时由 `prepare_game.py` 重定位。

## 备注

- 车流实例化后请乘 `U = 1.8281536`（或在 traffic 内部统一处理）；车辆内部不缩放。
- 甲板是 16×7 的平面，玩家/敌人平台字典可直接用 `deck_size_m`，不需要碰撞体。
- 3/4 前视因 16 m 货箱遮挡只能看到一台推进器外壳与两台火焰（另一台被货箱挡住）；后视和底部视角清楚显示两台完整的圆筒推进器及 0.73 m 的挂架间隙。
