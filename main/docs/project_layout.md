# TURN 工程目录

正式游戏从 `main/project.godot` 启动。团队交付以 `main/content/` 为主，菜单图片和界面分别维护在 `main/assets/ui/` 和 `main/ui/menu/`。调整源文件后运行 `python main/tools/run_turn.py --editor`，它会自动生成和导入运行资源。货舱 02 和坠击中庭的 `module.cfg` 给统一工程提供关卡配置，关卡从统一选关菜单进入。

## main 第一层

| 路径 | 用途 |
| --- | --- |
| `project.godot` | TURN 的 Godot 项目入口，声明主菜单、全屏设置和全局会话 |
| `export_presets.cfg` | 正式工程的导出配置 |
| `content/` | 关卡、敌人、主角、武器、地图原型和设计模板的源文件 |
| `assets/ui/backgrounds/` | 主菜单背景图 |
| `assets/ui/level_previews/` | 正式关卡卡片的缩略图，文件名与关卡目录表中的图片名一致 |
| `ui/menu/` | 主菜单、选关界面、布局和交互 |
| `core/` | `level_catalog.gd` 管理正式关卡入口、顺序、标题和缩略图，`session.gd` 管理切关、返回选关和全屏切换 |
| `tools/` | `run_turn.py` 准备并启动统一工程，`prepare_game.py` 收集素材并重写运行路径，`encounter_roster.py` 管理正式关卡使用的敌人依赖 |
| `docs/` | 项目目录说明和 [敌人动作与模型说明](enemy_design.md) |
| `runtime/` | 构建工具生成的 Godot 运行资源 |
| `build/` | 本地导出的试玩程序 |
| `.godot/` | Godot 导入和编辑器缓存 |

## content 的素材目录

| 一级目录 | 下一级目录及用途 |
| --- | --- |
| `audio/` | [可替换录音](../content/audio/README.md)，分通用、关卡和敌方 |
| `levels/` | 每个独立地图或关卡模块拥有自己的入口、地图脚本、专用素材和 README |
| `enemies/` | `mobs/` 收普通和精英敌人，`bosses/` 收 Boss，`shared/` 收多个敌人共用的战斗接口 |
| `characters/` | `vesper/` 收主角场景、程序化模型、骨架动作和材质。`vesper/integration/` 接入正式关卡战斗 |
| `weapons/` | `electric_sword/` 收电弧剑模型、材质、特效和预览场景 |
| `maps/` | `t1_city/`、`t2_terrain/`、`t3_spaceship/` 收地图原型，`_baseline/` 收这三组地图的历史初稿 |
| `templates/` | `enemy_design/` 收敌人制作可复用的场景、脚本和着色器模板 |

### 正式关卡

| 目录 | 关卡与内容 |
| --- | --- |
| `levels/cargo_hold2/` | 暗柜残躯初醒（货舱 02），包含开场、教学和撤离 |
| `levels/galleria/` | 危廊坠刃惊扉（坠击中庭），包含高低台地形、角色出生点和敌人配置 |
| `levels/panopticon/` | 寒瞳深锁旧玄机（回廊实验舱），包含中央收容区、闪回及返回实验室的演出 |
| `levels/warehouse/` | 地宫寻剑出（黑市），包含地下货场和装卸出口 |
| `levels/city_street/` | 雨陌突重围（城市街道），包含街道战斗和电梯转场 |
| `levels/roof_entry/` | 高顶侧迎霜锷（楼顶），包含设备区和人形刀客战斗 |
| `levels/rooftop_parkour/` | 悬流踏破云飞（楼顶跑酷），连接屋顶、车流和中心塔落客台 |
| `levels/shadow_chamber/` | 塔巅相见语皆非（天线广场），包含折相战斗和闪回结尾 |
| `levels/space_hull/` | 裂阳驰舰外（自由号 · 外壳），包含零重力移动和外壳战斗 |
| `levels/hangar/` | 白焰与君归（三号船坞），包含 Leviathan 首领战 |
| `levels/shared/` | 多关复用的玩家、界面、音效和部分材质 |

关卡内的 `src/` 存场景脚本，`gfx/` 和 `shaders/` 存着色器，`assets/` 存贴图、字体和音频等资源。共享组件放在实际使用它们的公共目录。关卡独有的布光、碰撞、出生点和刷怪配置随关卡维护。

### 敌人

| 一级分类 | 角色目录 |
| --- | --- |
| `enemies/mobs/` | `arc_sentinel/` 是近战兵，`mech_duelist/` 是人形刀客精英，`wheel_sentry/` 是单轮远程兵，`shard_phantom/` 是相位位移兵 |
| `enemies/bosses/` | `phase_boss/` 是折相，`leviathan/` 是机械章鱼 Boss |
| `enemies/shared/` | 目前包含 `encounter_unit.gd`，定义多个敌人在关卡里共用的血量、受击和阵亡接口 |

每个敌人占一个同级角色目录。已有的 `src/` 或 `scripts/` 存模型、动作与行为代码，`scenes/` 存模型、预览和实战场景，`gfx/` 或 `shaders/` 存专用着色器，`assets/` 存模型依赖的原始素材，`data/` 存动作轨迹等数据。接入主工程的专用适配脚本随角色维护。ARC Sentinel 和 Shard Phantom 的主工程适配在各自的 `integration/`，由构建工具读取。单轮巡射机甲的主工程接入复用它自己的战斗脚本。

## runtime 的生成目录

| 路径 | 内容 |
| --- | --- |
| `levels/` | 正式关卡入口、运行场景与地图脚本，各独立关卡按所属模块存放 |
| `enemies/mobs/`、`enemies/bosses/` | 被正式关卡引用的敌人。每个角色的 `design/` 存模型、动作和技能依赖，`encounters/<关卡模块>/` 存接入该模块的脚本 |
| `enemies/shared/` | 普通敌人共用的战斗接口 |
| `characters/player/` | 各关卡使用的输入、相机和玩家战斗脚本 |
| `characters/vesper/design/` | 所有关卡共用的 VESPER 主角模型、骨架、招式、材质及接入脚本 |
| `systems/` | 按关卡模块组织的配置、按键、战斗判定、弹体与公共服务 |
| `audio/` | 按模块归档的音效入口和合成音源 |
| `fonts/` | 界面字体资源。其中 `shared/` 收共用字体文件 |
| `shaders/` | 正式关卡使用的材质与后处理着色器 |
| `ui/` | 关卡内 HUD、暂停和调试界面 |
| `vfx/` | 粒子、影子、命中反馈等特效脚本 |
| `media/` | 构建时按需生成，收需要进入正式游戏的其他媒体素材 |
| `.files.json` | 构建工具用于更新和清理生成资源的清单 |

提交时从源目录编辑，并更新对应的 README。`runtime/`、`build/`、`.godot/` 和 `__pycache__/` 由本地工具生成。新关卡的入口和顺序登记在 [关卡目录表](../core/level_catalog.gd)，要接入正式关卡的敌人依赖登记在 [敌人接入配置](../tools/encounter_roster.py)。
