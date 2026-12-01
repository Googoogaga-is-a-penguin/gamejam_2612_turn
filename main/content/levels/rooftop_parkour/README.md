# 楼顶跑酷（rooftop_parkour）

> **状态：可完整游玩。** 13 关，从 80 m 写字楼顶出发，跨停车坪/连廊/第三栋楼，
> 跳上雨夜河上的悬浮车流，经上城区 CBD 回路战斗，最终乘蓝灯警车穿过体积云抵达
> 660 m 中心塔 60×60 平台。城市、车流、四类车、波次、河面镜像倒影、中心塔/云、
> 四套媒体幕墙系统与检查点/自动验收全部接入。

关卡 id：`rooftop_parkour`，关卡选择索引 **12**（第 13 关，0 起）。
场景：`res://runtime/levels/rooftop_parkour/main.tscn`
（源码 `main/content/levels/rooftop_parkour/`）。

## 关卡内容

- **4 km × 8 km 雨夜赛博城市**：下城 4×2 km、河 4×1 km、上城 4×3 km；程序化立面/
  湿地/雨/雾/体积云；2025+ 媒体幕墙、灯流、WANTED 通缉令与 CBD 广告。
- **四类悬浮车**：普通胶囊轿车（四角橙红推进器）、高档扁四面体（三角环焰）、
  大货车（外挂双圆筒推进器）、警车（方形站台+底部闪灯+尾推）。主车队现在
  同时包含四类车的实车模型。
- **连续车流**：C 楼前 4 条车道、约 192 辆全部可站的悬浮车（俯视面密度约 70%），
  永远在江面上循环；主车队 8 辆在其中穿梭，错过一波仍有车可跳。
- **上城 Bund 天际线**：外滩式滨江排楼——穹顶银行、钟楼、阶梯塔、双塔连桥、
  扭转玻璃塔五座结构各异的标志建筑，配 100–210 m 宽的巨型企业灯牌/广告，
  以及 1.7 km 连续亮起的滨江堤岸灯线；从 C 顶即可一眼分辨上下城。
- **车流战斗**：主车队 8 辆、C 顶 boarding、过江、上城 4.8 km 回路；
  蓝灯目标车、3 车最终波、高线循环、穿云爬升。
- **敌人波次**（自动验收 PASS）：停车坪 3 ARC + 3 弯 ×(SHARD+ARC)=9，
  另加 C 楼前连廊哨兵 1 =10；过江 1 刀客+2 wheel=3；上城
  2×(1 刀客+1 wheel+2 ARC)=8；最终波 2×(2 wheel+1 ARC)+2 刀客=8。
  清场前目标车不出现；最终波清完后目标车才爬升。
- **分片预载**：停车坪敌人按玩家前进距离每帧最多建 1 个，连廊哨兵优先；
  到 B 坪只做 visible/process 激活，不再一次创建 9 个 rig 卡死几秒。
- **坠落**：A/B/C 掉下去一路落到街面才复位（河段落到水面），不再半空判死；
  复位保留 HP，回到最近检查点/当前车甲板。
- **河面镜像倒影**：38 座对岸发光塔+中心塔的镜像灯群（1 draw）、半透明水面、
  波纹/雨点/船尾迹；C 顶正常视角即可看到成排彩色竖影。
- **中心塔**：120→60 m 收分基座、60×60 塔身、外骨骼/塔冠/4 根天线、4 层云盘、
  顶部 60×60 平台（以后内容）。

## 飞行检查（验收）

- 跳跃：A→B **16 m / 降 5 m**、B→连廊 **12 m / 升 1 m**、连廊→C **12 m / 升 1 m**；
  真实 rig 极限 18.54 / 14.38 / 14.38 m，余量 ≥2.3 m（`design/JUMP_REPORT.md`）。
- 自动验收：`[autotest] RESULT PASS`，9→0 / 3→0 / 8→0 / 8→0，ascent/finish 全过。
- 碰撞：停车坪太阳能阵列/机柜/风管/门斗用 `MoveSolver` 挡人；S 通道可全程走通。
- 性能（1600×900，默认 3D 0.82 FSR，GTX 1650）：空跑 A 顶 87 / 停车坪 93 /
  上城回路 118 fps；停车坪 9 敌人 66 fps。原生 1.0 下 55–119 fps。


## 从哪进

```bash
cd /dat/projects/gamejam_2612_turn
flock /tmp/opencode/rooftop/build.lock python3 main/tools/prepare_game.py
cd main
~/.local/bin/godot --headless --path . --import
DISPLAY=:10 ~/.local/bin/godot --path .
```

关卡选择里选「楼顶跑酷」。也可直接截图：

```bash
DISPLAY=:10 ~/.local/bin/godot --path main -- \
  --rooftop-capture --capture-level=rooftop_parkour \
  --capture-out=/tmp/opencode/rooftop/renders/skeleton_final \
  --capture-shots=/tmp/opencode/rooftop/renders/skeleton_shots.json \
  --capture-size=1600x900
```

### 调试 / 基准参数

只影响调试，不改变正常游玩：

| 参数 | 作用 |
|---|---|
| `--rooftop-skeleton` | 不加载 route 覆盖 + 不加载任何模块，只看内置 A/B/C |
| `--rooftop-no-route` | 强制内置 A/B/C 占位（不读 route_builder） |
| `--rooftop-no-modules` | 不加载 city/route/river/central/traffic/fx |
| `--rooftop-hide=city,fx,...` | 按 key 跳过模块（ablate 用），可逗号分隔 |
| `--rooftop-hide-rain` | 隐藏名字含 `rain`/`splash` 的 fx 子树（粗粒度 ablate） |
| `--rooftop-phase=parking` | 启动即 `set_phase()`（只切阶段，不传送） |
| `--rooftop-skip-to=parking` | 传送到该阶段可玩位置并触发对应波次（parking/roof_c/river_wave/upper_waves/target_appears/ascent/finish） |
| `--rooftop-autotest` | 端到端自动验收：逐阶段传送→刷怪→kill_all→清场检查→`[autotest] RESULT PASS/FAIL` 后退出（`--autotest-quit=0` 不退出） |
| `--rooftop-god` | `rules.god_mode=true`，带怪截图/自动验收不被打死 |
| `--rooftop-skip-prewarm` | 关卡级硬跳过 session 的分帧着色器预热（Main 根 `skip_shader_warmup` meta） |

`--rooftop-skip-prewarm` 是给 capture/bench 的；正常游玩不传，仍走分帧预热。
它会在 `start_level` 开头给 Main 根打 `skip_shader_warmup` meta，session 的
`_warmup_shaders_sliced` 直接 return；同时把本关材质标为已热（补充 startup
precompiler）。

## 主路线（全部真实米，落 Godot 乘 U = 1/0.547）

| 节点 | 尺寸 / 坐标 | 可站高度 | 说明 |
|---|---|---|---|
| 起点楼 A | 楼体 60×60，中心 (0, 1800)；上部 40×40 塔身 | 80 | 出生 / 检查点 (0, 80, **1792**)，朝 +Z，留 28 m 助跑到 z=1820 |
| 停车坪 B | 坪 15×80，z 1836..1916；主塔 15×80 贴在 +X 侧，高 320 | 75 | A 边缘 z=1820 → B 近边 1836：**16 m，下降 5 m** |
| 连廊 | 8×8，中心 (0, 1932) | 76 | B 远边 z=1916 → 连廊近边 1928：**12 m，上升 1 m** |
| 三号楼 C | 40×40，z 1948..1988 | 77 | 连廊远边 1936 → C 近边 1948：**12 m，上升 1 m** |
| 河岸 | C 河侧边缘 z=1988；河面 z 2000..3000，y=-8 | — | C 顶俯瞰河、船、远处上城 |
| 地面 | y=0，占位程序噪声着色器 | — | 正式水面/湿地由 river/fx 替换 |

跳跃数值来自 recon-move 的 60 Hz 真 rig 模拟：下降 5 m 极限 18.65 m（留 2.65 m）、
+1 m 极限 14.32 m（留 2.32 m）。**不要为了“更好跳”改这三段距离**；要改先看
`/tmp/opencode/rooftop/design/ARCH.md` 的跳跃报告。

B 楼的解释（给 route agent）：停车坪是挂在 320 m 主塔 **西侧** 的悬挑停车层
（坪 x±7.5，主塔 x 7.5..22.5）。近端锁门开在主塔西墙 z≈1838..1841，
门斗外凸到坪上；门内暖光 + 柜台 + `LOCKED` 标牌可透视。若 route agent 要改成
“塔在坪正上方/正下方”的体量，直接在 `route_builder.gd` 覆盖 `solids/platforms`
并替换占位几何即可。

## 碰撞 / 导航约定

引擎不用网格碰撞，玩家移动只认 arena 元信息：

- `platforms`：`{c, hx, hz, h, strict?}` 轴对齐可站台面（world units）。
  A 顶、B 坪、连廊、C 顶各一块。
- `solids`：`AABB` 实体（world units），给刀身地形 / DeathField / nav 用。
  A 楼体+塔身、B 坪楼体、B 主塔、连廊、C 楼体、门斗。
- `cover`：竖直圆柱 `{c, r, h, cam}`，只挡玩家/相机；`r` 里含引擎的 1.2 u
  膨胀（`Hit.resolve_circles` 会减掉 1.2 再夹 0.35 u 最小物理半径）。
  A 顶东西女儿墙、B 坪西/近端栏杆、B 主塔西墙、门斗、连廊两侧栏杆、C 顶东西矮墙。
- `walls`：本骨架留空；route 覆盖可自带（注意 LevelGeometry 把 `h` 当绝对顶、
  DeathField 把 `h` 当高度，两者只在 `base_y=0` 时一致）。
- `bounds`：起点区 300×310 m 的 AABB（world units）。**不要给 4 km 全图**：
  LevelGeometry/NavField 会按 2 u / 4 u 网格爆炸。车流阶段
  `_apply_guard_for_phase()` 会把它换成大 AABB（只影响 `player._clamp_to_arena`，
  不会重建 nav/geometry/DeathField）。
- `nav_spec()`：本关返回 `platforms: true`，cover/walls 不转障碍；route 覆盖的
  `arena["nav_spec"]` 优先。

## 出生 / 检查点 / 坠落

坑：`player.reset(xf)` 最后会把 `rig.position.y` 拉回 `ground_height`（reset 前被
置 0），80 m 出生点会直接丢。`rooftop_level.gd` 在 `super.start_level()` 之后
手动恢复 `rig.position = spawn.origin`、`rig.ground_height = spawn.y`，再
`cam.snap(arena)`；重开/死亡同样走这条路径。

检查点：

| 阶段 | 位置 (m) | 说明 |
|---|---|---|
| `roof_a` | (0, 80, 1792) | 出生 |
| `parking` | (0, 75, 1852) | 落到 B 坪后自动切换 |
| `roof_c` | (0, 77, 1962) | 到连廊/C 近边后自动切换 |
| `river_wave` | 占位 (0, 62, 2000) | traffic agent 用 `set_checkpoint("river_wave", xf)` 覆盖 |

- 掉出平台：当前阶段检查点，**保留 HP**（`player.reset` 后回写 hp）。
- 触发：y < -20 m；或低于检查点 8 m（车流阶段 20 m）；或离开 `route_guard`
  的 x 半宽 / z 范围。复位有 1 s 冷却，避免连续触发。
- `player.step → level.constrain_player()` 里检查，镜头/刀身当帧就位。

## 流程 / 对外接口

阶段：`roof_a → parking → roof_c → river_wave → upper_waves →
target_appears → ascent → finish`。

- 自动推进：A→B 落地、B/连廊→C；`river_wave` 只有在 traffic 模块
  `get_ride_platforms()` 里真有车、且玩家落到车顶时才推进。
- 其余阶段由 gameplay/traffic 调 `set_phase(p)`。
- `set_checkpoint(p, xf_or_pos, yaw)` / `respawn_at_checkpoint()` /
  `set_route_guard(half_width, z_min, z_max, cx)`（world units）/
  `clear_route_guard()`。
- HUD 敌人数：waves 直接 append 到 `enemies`，`step()` 每帧同步
  `total_enemies = enemies.size()`，避免 9 个敌人存活却显示 0。
- 刷怪接线（recon-enemy 的 `src/level/rooftop_waves.gd`，无 class_name）：
  `var waves`；`start_level` 里 `load(...).new(); waves.setup(self)`。
  `_spawn_enemies()` 不刷；`step_cinematic()` 调 `waves.carry(dt)`；
  `_clamp_enemy()` 优先 `waves.clamp_enemy(e)`；`phase_visible(e)` /
  `choose_phase_point(e)` 转发；`spawn_parking_wave()` / `spawn_river_wave()` /
  `spawn_upper_waves()` / `spawn_final_wave()` 调 waves 并把返回的敌人 append 到
  `enemies`；`on_enemy_died()` 调 waves 清场判定，`set_phase()` 由本脚本管理。
  文件缺失时打印 `[rooftop] waves module missing: ...` 继续跑。
- `can_advance()` 只在 `phase == "finish"` 为 true，防止清完第一波按 N 跳过整关。

## 模块加载

关卡脚本按固定顺序加载，路径相对关卡运行时根目录：

| key | 运行时路径 | 源码位置 |
|---|---|---|
| city | `res://runtime/levels/rooftop_parkour/city/city_root.tscn` | `src/city/` |
| route | `.../route/route_root.tscn` | `src/route/` |
| river | `.../river/river_root.tscn` | `src/river/` |
| central | `.../central/central_root.tscn` | `src/central/` |
| traffic | `.../traffic/traffic_root.tscn` | `src/traffic/` |
| fx | `res://runtime/vfx/rooftop_parkour/fx_root.tscn` | `src/fx/`（prepare 映射到 vfx/） |

- 缺失：打印 `[rooftop] module missing: <path>` 后继续跑；其他模块和占位 A/B/C
  照常工作。
- 加载后 `add_child` 到 LevelUnit（不是 arena 根，避免 StaticBatch 切块），
  再统一调 `setup(ctx)`。每个模块只 `setup` 一次（`_setup_done`）。
- `ctx`（`level.module_ctx`）：
  `{level, player, cam, arena, phase, city, route, river, central, traffic, fx}`。
- 可选钩子：`setup(ctx)`、`on_phase(phase)`、`on_checkpoint(phase)`。
- 顺序固定 city→route→river→central→traffic→fx。

### route 覆盖接口

`rooftop_level.gd` 在 `super.start_level()` **之前**检查
`runtime/levels/rooftop_parkour/route/route_builder.gd`：

- 存在且 `build()` 返回 `{node: Node3D, player_spawn, platforms, ...}` →
  通过 `RooftopArena.set_route_override()` 交给 arena；缺省字段
  （bounds/floor_y/solids/cover/checkpoints/...）由 arena 补齐。
- 不存在/解析失败/返回不合法 → 打日志并回退到本文件内置的 A/B/C 占位。
- route 也可以在 `arena["checkpoints"]`、`arena["route_guard"]`、
  `arena["nav_spec"]` 里给本关流程提供数据。

## 占位与已知限制

- A/B/C、门斗、栏杆是程序化占位（Kit 程序材质），**没有做 S 形太阳能板/天线/
  风管、窗框、倒角、雨水痕迹**；route agent 负责。
- 地面/河面是临时 `ShaderMaterial`（程序噪声/网格/假倒影），节点在组
  `rooftop_placeholder` 里（`PlaceholderGroundLower/Upper`、`PlaceholderRiver`），
  river/fx 可直接 `hide()`/替换。正式水面、湿地、反射、雨、云、后处理由 river/fx 做。
- 环境由 arena 里的 `RooftopEnvRig`（WorldEnvironment）+ 月光/城市补光负责；
  fx 模块加载后会接管天空/雨/雾，可能需要隐藏/合并这套临时环境。
- 没有敌人、没有车流、没有上城、没有最终塔、没有剧情；`_spawn_enemies()` 等是空函数。
- `--rooftop-capture` 截图时若窗口失焦会被自动暂停；`main/core/session.gd` 里
  已加 `--rooftop-capture` 特判跳过 focus-loss 自动暂停（仅影响 capture）。
- 全量 `prepare_game.py` 期间其他 agent 还在写本目录；构建被
  `res://runtime/...` 硬编码或解析错误卡住时，本关的模块缺失降级会保证仍能进关。
  最终交付前需再跑一次全量构建确认。

## 自测记录

- `python3 main/tools/prepare_game.py`：通过（11 modules / 797 resources）。
- 数值检查（headless，真实 arena 数据）：A/B/C/连廊 7 个路线节点台面高度全部
  吻合；A→B 16 m/−5 m、B→连廊 12 m/+1 m、连廊→C 12 m/+1 m；3 个检查点都有
  台面支撑；bound AABB 300×310 m。
- 骨架验收截图（`--rooftop-skeleton`，无模块，1600×900）：
  `/tmp/opencode/rooftop/renders/skeleton_verify/` 7 张（44–80 fps）。
- 集成截图（全模块 + route 覆盖，1600×900）：
  `/tmp/opencode/rooftop/renders/skeleton_final/` 7 张。
- 全模块 + `--rooftop-skip-prewarm` 单张：`/tmp/opencode/rooftop/renders/full_skip_prewarm2/`
  （1280×720，5.2 fps sustained；进关 54.3 s——硬跳过着色器预热后仍是
  city/route/traffic 的 setup/流式开销，非本骨架）。
- 骨架 + `--rooftop-skip-prewarm` 进关 14.6 s。
- 加载 profile（`[loadprof]`，GPU 被其他 agent 占满时测的，数值偏高）：
  `super_start_level=23.3 s`、`load_modules=8.5 s`（含 traffic 的 `_ready`）、
  `setup_waves=2.6 s`、route/其他模块 setup≈0。瓶颈在基础 arena 装配和
  traffic/city，不在本关的 4 块平台。
- autotest（headless，隐藏 city/river/central/fx，`--rooftop-no-route`）：
  **RESULT PASS**
  ```
  parking OK (9 -> 0)
  roof_c OK
  river_wave OK (3 -> 0)
  upper_waves OK (8 -> 0)     # 先把车流 debug_set_convoy_s(0,"loop") 切到上城
  target_appears OK (target=true, final 8 -> 0)
  ascent OK
  finish OK
  ```
  独立运行（不经过 capture driver）：
  ```bash
  ~/.local/bin/godot --headless --path main -- --rooftop-autotest --rooftop-no-route --rooftop-hide=city,river,central,fx --no-mouse-capture
  ```
  `menu.gd` 在 `--rooftop-autotest`（且非 capture）时直接 `TurnSession.open_level(12)`；
  level 跑完打印 `[autotest] RESULT PASS/FAIL` 并退出（`--autotest-quit=0` 可保留）。
