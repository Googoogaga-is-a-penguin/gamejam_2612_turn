# 高档悬浮轿车 — 预览与验收报告

日期：2026-12-01。作者：vehicle-luxury（子代理）。
目录：`main/content/levels/rooftop_parkour/src/vehicles/luxury/`

## 1. 交付物

| 文件 | 说明 |
|---|---|
| `luxury.tscn` | 车辆根场景（`Node3D` + `Deck` + `Flames`） |
| `luxury.gd` | 程序化构建、材质、纹理生成、`set_engine` / `set_lod` |
| `hull_builder.gd` | 车体/细节/火焰几何（无全局 `class_name`，由 `preload` 引用） |
| `preview.tscn` / `preview.gd` | 自包含预览：天空/湿地/霓虹/雨/灯光/固定 1600×900 SubViewport/截图/manifest |
| `gfx/*.gdshader`, `gfx/luxury_common.gdshaderinc` | 14 个着色器 + 公共噪声库 |
| `README.md` | 接口、运行方式、集成注意事项 |
| `PREVIEW_REPORT.md` | 本报告 |

源码按约定使用 `res://rooftop_parkour/src/vehicles/luxury/...`。构建时 `prepare_game.py`
重定位到：

```
main/runtime/levels/rooftop_parkour/vehicles/luxury/
```

已用 `flock /tmp/opencode/rooftop/build.lock python3 main/tools/prepare_game.py` 验证：
`Prepared 11 scene modules and 803 resources.`，无 ValueError、无重复 `class_name`。

## 2. 关键数据

| 项 | 值 |
|---|---|
| `vehicle_kind` | `luxury` |
| 车体尺寸 | **6.78 m**（Z）× **3.40 m**（X）× **1.80 m**（Y，甲板顶到最低点） |
| 甲板 | `deck_size_m = Vector2(4.0, 2.4)`，`y = 0`，碳纤维平板 |
| 甲板中心 | 根原点 `(0, 0, 0)`；`Deck` Marker3D 位于原点 |
| 前进方向 | `local -Z` |
| 巡航速度 | `22.0 m/s` |
| 三角面数 | **9 660**（车身 + 细节 + 三层火焰；见 manifest） |
| 推进环 | 连续三角环，160 段采样，前尖 `z=-1.95`、后缘 `z=1.95`、半宽 `1.36 m`，喷口 `y=-1.66` |
| 火焰 | 3 层加法帘（core / plume / halo），物体空间噪声，`set_engine` 调长度/亮度 |
| 纹理 | 运行时生成 4 张切空间法线 `ImageTexture`（细橘皮 / 闪粉 / 拉丝 / 碳编织），无外部贴图 |
| 根缩放 | 1.0（按米；traffic 乘 `U`） |

## 3. 预览运行

```bash
cd /dat/projects/gamejam_2612_turn
DISPLAY=:10 godot --path main \
  res://runtime/levels/rooftop_parkour/vehicles/luxury/preview.tscn \
  -- --no-mouse-capture
```

预览内部用 `SubViewport(1600×900)` 渲染，因此即使主工程强制全屏/1920×1080，PNG 仍是
**1600×900**。输出：

```
/tmp/opencode/rooftop/renders/vehicles/luxury/
```

| 机位 | 文件 | 相机（位置 → 目标，FOV） | 检查点 |
|---|---|---|---|
| 3/4 前视 | `3q_front.png` | `(5.40,1.40,-7.30) → (0,-0.90,0.15)`，40° | 尖头/机盖折线、前灯、甲板镀铬边、玻璃座舱 |
| 侧视 | `side.png` | `(10.90,0.35,0.20) → (0,-0.95,0.15)`，30° | 宽臀窄顶楔形、镀铬腰线、侧裙灯、尾灯、火焰帘 |
| 3/4 后视 | `3q_rear.png` | `(-5.00,1.75,7.30) → (0,-0.85,0.10)`，40° | 贯穿尾灯、boat-tail、底部三角环/火焰、尾扩散器 |
| 底部推进器 | `underside_ring.png` | `(2.80,-3.26,2.40) → (0,-1.55,0.15)`，72° | 连续三角环喷口、26 片散热肋、喉道辉光、火焰帘 |
| 额外 hero | `hero.png` | `(7.40,2.90,-9.00) → (0,-0.70,0.20)`，33° | 整体比例/材质反射 |

所有图均由 `read` 工具逐张检查：非黑屏、非低模、可见棱角折面、连续三角火焰环、金属/玻璃/
灯组材质。manifest 同时包含每张图的尺寸、相机、FPS 采样和实际三角数。

## 4. 材质/法线核对

- **车漆** `luxury_paint.gdshader`：深蓝黑金属漆，程序闪粉 + 板缝（`z = -1.82 / 0.58 / 2.58`
  三条纵缝）+ 雨珠 + `CLEARCOAT`；两张生成法线（细橘皮/闪粉）按物体空间三向投影混合。
- **甲板碳纤维** `luxury_carbon.gdshader`：2×2 斜纹（`weave_scale` 可调）+ 生成编织法线 +
  蚀刻边框 + 微徽记自发光。
- **镀铬** `luxury_chrome.gdshader`：拉丝法线、脏污、菲涅尔冷色偏；用于甲板包边、腰线、
  窗框、A/B/C 柱、尾部饰条、环唇、散热肋。
- **玻璃** `luxury_glass.gdshader`：茶色、菲涅尔透明度、Voronoi 雨滴、流痕、生成法线、
  极弱内透雾；后面是可见的绗缝皮革座舱/方向盘/屏幕/氛围灯。
- **内饰** `luxury_interior.gdshader`：菱形绗缝、缝线、AO；`interior_floor` 用低对比度版本。
- **底壳** `luxury_under.gdshader`：机加工同心纹、加强筋、热变色、青色检修线。
- **灯组** `luxury_light.gdshader`：blade/LED 点阵/分段尾灯/氛围灯带四种 style，程序图案 +
  微呼吸；前灯冷白、尾灯红、侧裙青蓝。
- **火焰/喉道**：`luxury_flame.gdshader`（三层加法、物体空间无缝噪声、顶点扰动）+
  `luxury_throat.gdshader`（连续环形等离子喉道）。
- **预览 stage**（不属于车）：`luxury_sky` / `luxury_ground` / `luxury_softbox` /
  `luxury_neon` / `luxury_rain`。

> 车体所有可见表面均为 `ShaderMaterial`，没有使用 `StandardMaterial3D`。预览远景剪影板
> 为 stage 装饰，使用标准材质，与车辆资产无关。

## 5. 验收清单

- [x] 根原点 = 甲板顶面中心，甲板 `y=0`，车体 `y<0`，`-Z` 前进，根 scale=1。
- [x] `vehicle_kind="luxury"`，`length_m/width_m/height_m`，`deck_size_m=Vector2(4.0,2.4)`，
      `cruise_speed_mps=22`。
- [x] `Deck` Marker3D 与 `Flames` Node3D 子节点存在。
- [x] `set_engine(power)` 0..1（火焰长度 26%..100%、亮度/喉道/侧裙灯响应）。
- [x] `set_lod(0/1)`（0：细节+内饰+halo；1：隐藏小件/内饰/halo，关车身投影）。
- [x] 扁四面体/棱角：窄顶甲板 + 宽臀 + 三角底壳 + 锐利折线 + 镀铬腰线。
- [x] 底部连续三角环形尾焰（160 段连续环，非三个点），三层火焰帘 + 动态噪声。
- [x] 深色车漆/镀铬/玻璃/内透光/侧裙灯/前灯/尾灯；程序纹理 + 生成法线。
- [x] 三角面 9 660（8k–25k 内）。
- [x] `preview.tscn` 在构建后的主工程中运行，5 张 1600×900 PNG + manifest。
- [x] `prepare_game.py` 构建通过，路径重定位正确。

## 6. 已知边界

1. 车辆不含碰撞体/物理（按 `vehicle_interface.md`，车流用平台字典承载玩家）。
2. `get_far_mesh()` 返回 `null`；远景建议 traffic 直接实例化场景并 `set_lod(1)`，
   或后续统一做 MultiMesh 合并（当前环/火焰是多个材质，单 mesh 合并会丢自发光）。
3. 玻璃使用 alpha 混合；与雨/其它透明物体的排序由渲染层处理，极端重叠时可能有排序伪影。
4. 火焰亮度按预览的 bloom/曝光调；关卡内 fx 环境不同，可在 `luxury.gd::_make_materials()`
   或 `set_engine()` 里微调 `intensity`，不改几何。
5. 内饰为「透过茶色玻璃可见」的低细节版本，不面向第一人称座舱视角。

## 7. 截图路径

```
/tmp/opencode/rooftop/renders/vehicles/luxury/3q_front.png
/tmp/opencode/rooftop/renders/vehicles/luxury/side.png
/tmp/opencode/rooftop/renders/vehicles/luxury/3q_rear.png
/tmp/opencode/rooftop/renders/vehicles/luxury/underside_ring.png
/tmp/opencode/rooftop/renders/vehicles/luxury/hero.png
/tmp/opencode/rooftop/renders/vehicles/luxury/manifest.json
```
