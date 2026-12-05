# How Much of the World Can You Turn Your Back On

团队交付统一放在 `main/content/`，按关卡、敌人、主角、武器、地图和模板归档。每份交付和它的模型、动作、材质、说明及验证场景放在一起。未接入正式关卡的敌人也收在敌人分类下。

从 GitHub 下载源码后，请先看[首次启动](#首次启动)。正式游戏的 Godot 工程入口是 `main/project.godot`。

## 文件结构

[查看 main 的分层目录说明](main/docs/project_layout.md)。

| 目录 | 内容 |
| --- | --- |
| `main/content/levels/` | 主线关卡、旧测试地图与共用关卡组件的源码 |
| `main/content/enemies/mobs/` | [人形刀客](main/content/enemies/mobs/mech_duelist/README.md)、[ARC Sentinel](main/content/enemies/mobs/arc_sentinel/README.md)、[单轮巡射机甲](main/content/enemies/mobs/wheel_sentry/README.md)、[Shard Phantom](main/content/enemies/mobs/shard_phantom/README.md) |
| `main/content/enemies/bosses/` | [折相](main/content/enemies/bosses/phase_boss/README.md)、[Leviathan](main/content/enemies/bosses/leviathan/README.md) |
| `main/content/characters/` | [VESPER 主角](main/content/characters/vesper/README.md) |
| `main/content/audio/` | [关卡、通用和敌方的可替换录音](main/content/audio/README.md) |
| `main/content/weapons/` | [电弧剑](main/content/weapons/electric_sword/README.md) |
| `main/content/maps/` | [城市、地形、飞船地图实验](main/content/maps/README.md)及 `_baseline/` 历史初稿 |
| `main/content/templates/` | [敌人设计套件](main/content/templates/enemy_design/README_kit.md) |
| `main/assets/ui/`、`main/ui/` | 菜单背景、关卡缩略图、菜单和选关界面 |
| `main/core/`、`main/tools/` | 游戏会话、关卡目录和资源构建工具 |
| `main/runtime/` | 构建生成的运行资源，按关卡、敌人、音效、角色、着色器和界面分目录 |
| `main/docs/`、`main/build/` | [敌人设计说明](main/docs/enemy_design.md)与发行文件 |

### 正式关卡源文件

| 顺序 | 关卡 | 维护位置 |
| --- | --- | --- |
| 1 | 暗柜残躯初醒（货舱 02） | [levels/cargo_hold2](main/content/levels/cargo_hold2/) |
| 2 | 危廊坠刃惊扉（坠击中庭） | [levels/galleria](main/content/levels/galleria/) |
| 3 | 寒瞳深锁旧玄机（回廊实验舱） | [levels/panopticon](main/content/levels/panopticon/) |
| 4 | 地宫寻剑出（黑市） | [levels/warehouse](main/content/levels/warehouse/) |
| 5 | 雨陌突重围（城市街道） | [levels/city_street](main/content/levels/city_street/) |
| 6 | 高顶侧迎霜锷（楼顶） | [levels/roof_entry](main/content/levels/roof_entry/) |
| 7 | 悬流踏破云飞（楼顶跑酷） | [levels/rooftop_parkour](main/content/levels/rooftop_parkour/) |
| 8 | 塔巅相见语皆非（天线广场） | [levels/shadow_chamber](main/content/levels/shadow_chamber/) |
| 9 | 裂阳驰舰外（自由号 · 外壳） | [levels/space_hull](main/content/levels/space_hull/) |
| 10 | 白焰与君归（三号船坞） | [levels/hangar](main/content/levels/hangar/) |

打通天线广场后，闪回结束。主角回到回廊实验舱完成自毁及失压演出，随后进入自由号 · 外壳。共享的玩家控制、界面与材质工具放在 [levels/shared](main/content/levels/shared/)。旧测试地图的源码仍可供团队预览和复用。

各关卡自带的合成音效源码在对应关卡的 `src/audio/`，构建时归到 `main/runtime/audio/`。编辑请从 `main/content/` 的原件开始。正式关卡使用 `main/project.godot` 启动。敌人与其他独立素材可以用各自的 `project.godot` 预览。

主线关卡共用 [VESPER v2](main/content/characters/vesper/README.md) 的机体、武器和动作。主角修改提交到 `main/content/characters/vesper/`，关卡自己的按键、相机和战斗参数随该关卡维护。

## 正式关卡敌人

| 敌人 | 关卡中的数量和用途 |
| --- | --- |
| ARC Sentinel | 基础近战小兵 |
| 单轮巡射机甲 | 远程射手 |
| Shard Phantom | 回廊实验舱等关卡的相位位移怪 |
| 人形刀客 | 楼顶战斗等关卡的近战精英 |
| 折相 | 天线广场首领 |
| Leviathan | 1，三号船坞首领 |

构建工具提取各关卡需要的敌人依赖。普通敌人使用原设计工程的模型、动画和专用脚本，折相使用自身的完整战斗控制器。

## 后续提交素材

按素材最终在游戏里的用途提交源码。更新已有内容时，修改对应的现有目录。新增内容时，在对应类别下用小写英文和下划线建立单独目录。

| 要提交的内容 | 放置位置 |
| --- | --- |
| 可玩的关卡、布光、碰撞、出生点和刷怪配置 | `main/content/levels/<关卡名>/` |
| 普通或精英敌人、Boss | 小兵和精英放 `main/content/enemies/mobs/`，Boss 放 `main/content/enemies/bosses/`，每个敌人占一个目录 |
| 多个敌人共用的战斗接口或工具脚本 | `main/content/enemies/shared/` |
| 主角模型、骨架、动作与材质 | `main/content/characters/<角色名>/` |
| 独立武器的模型、动作和特效 | `main/content/weapons/<武器名>/` |
| 地图试验、原型和历史方案 | `main/content/maps/` 下对应主题的目录 |
| 关卡内合成音效 | 对应关卡的 `src/audio/` |
| 游戏音效录音 | [`main/content/audio/`](main/content/audio/README.md)，按通用、关卡或敌人提交 |
| 贴图及其他原始素材 | 使用它们的关卡、敌人或角色目录中的 `assets/` |
| 主菜单背景、关卡缩略图和菜单代码 | 图片放 `main/assets/ui/backgrounds/` 或 `main/assets/ui/level_previews/`，菜单代码放 `main/ui/menu/` |

模型、动作、着色器和预览场景随对应交付维护。可替换录音统一放到音效目录。随素材提交或更新 `README.md`，写明预览入口、依赖和接入的关卡。未接入关卡的敌人也放在相应的敌人类别下。

- **调整现有关卡的刷怪**：改该关卡的源文件。新增正式关卡时，同时更新 `main/tools/prepare_game.py` 和 `main/core/level_catalog.gd`。
- **把新敌人接入游戏**：更新关卡中的刷怪入口，并在 `main/tools/encounter_roster.py` 中声明共享模型和控制器依赖。关卡专用的接入脚本随关卡维护，敌人自身的模型和动作随敌人维护。
- **提交和验证**：从最新 `main` 建分支，使用项目内相对路径，保留 Godot 资源的 `.uid` 和导入设置。运行下方构建命令，打开受影响的关卡或预览，然后发起合并请求，写明素材路径和验证结果。
- **生成目录**：`main/runtime/`、`main/build/`、`.godot/` 和 `__pycache__/` 由本地工具生成。提交源文件即可，试玩包单独分发。

### 替换游戏音效

录音统一提交到 `main/content/audio/`。照[音效文件名清单](main/content/audio/README.md)命名，支持小写 `.wav`、`.ogg`、`.mp3`。每项选一种格式即可。保存后关闭游戏，重新运行「启动试玩」，启动器会自动导入录音。已导出的试玩包需要重新导出才会包含新录音。

- **全局替换**　把 `parry.wav` 放进 `main/content/audio/common/`，就会替换共用的弹反声。
- **只改某一关**　把 `parry.wav` 放进 `main/content/audio/levels/cargo_hold_02/`，只覆盖货舱 02 的弹反声。同一目录的 `cargo_alarm.wav` 替换货舱警报。
- **改敌人的专用声音**　把录音放进下表对应目录。例如刀客的蓄力声用 `charge.wav`。

| 敌人 | 专用录音替换 |
| --- | --- |
| 人形刀客 | 已接入 · [刀客文件名清单](main/content/audio/enemies/mobs/mech_duelist/README.md) |
| 单轮巡射机甲 | 已接入 · [单轮文件名清单](main/content/audio/enemies/mobs/wheel_sentry/README.md) |
| 折相 | 已接入 · [折相文件名清单](main/content/audio/enemies/bosses/phase_boss/README.md) |
| ARC Sentinel | 暂无专用替换入口。挥刀等声音使用通用或当前关卡音效。 |
| Shard Phantom | 暂无专用替换入口。提示音、挥刀和相位投射物等使用通用或当前关卡音效。 |
| Leviathan | 三号船坞首领，使用通用或关卡音效。可在 `main/content/audio/levels/hangar/` 放入 `gaze_alert.wav` 替换本关的注视预警声。 |

同一音效优先使用当前关卡的录音，其次使用通用录音。录音缺失时，有合成音的项目继续使用原音，仅录音的项目保持静音。已接入的敌人专用录音优先用于该敌人对应的动作。替换共用录音会影响所有使用该声音的单位。

提交时把原始文件放进上述源码目录。运行目录 `main/runtime/` 由启动器生成。

## 首次启动

下载并完整解压仓库，或克隆整个仓库。安装 Python 3 和 Godot 4.7.2。

- **Windows**　双击仓库根目录的 `启动试玩.cmd`。首次找不到 Godot 时，在弹窗里选择已安装的 Godot `.exe`。启动器会自动生成并导入运行资源。
- **macOS / Linux**　在仓库根目录运行 `python3 main/tools/run_turn.py`。可以用 `--godot /路径/Godot` 指定引擎，macOS 也支持传入 `Godot.app`。
- **Godot 编辑器**　运行 `python main/tools/run_turn.py --editor`。也可以先用 `--import-only` 准备资源，再导入 `main/project.godot`。Windows 上可将 `python` 写成 `py -3`，macOS / Linux 可用 `python3`。

货舱 02 和坠击中庭的目录是正式关卡源码，统一从游戏选关进入。`res://core/interaction_bindings.gd` 对应仓库的 `main/core/interaction_bindings.gd`。Godot 项目管理器里有旧关卡入口时，重新导入 `main/project.godot`。

游戏默认全屏，按 **F11** 切换全屏与窗口，关卡内按 **F1** 返回选关。

## 导出 Windows 试玩版

导出需要与 Godot 4.7.2 版本匹配的导出模板（`4.7.2.stable`）。Windows 构建默认启用 **Direct3D 12**（`rendering_device/driver.windows="d3d12"`），兼容常规 Intel / AMD / NVIDIA 显卡及搭载骁龙 X / Adreno X1-85 的 Surface Pro 11 等 Windows on ARM 设备。

在 Linux / macOS / Git Bash 下可直接运行一键打包脚本：

```bash
# 同时导出通用 x86_64 版 (main/build/windows/) 与原生 ARM64 版 (main/build/windows_arm64/)
./package.sh win

# 或仅导出指定架构
./package.sh win-x64
./package.sh win-arm64
```

在 Windows PowerShell 下也可直接调用打包器：

```powershell
py -3 -X utf8 main/tools/package_game.py win
```

`main/runtime/`、`main/build/` 和 Godot 缓存都是本地生成目录。普通 Intel / AMD 电脑分发 `main/build/windows/How Much of the World Can You Turn Your Back On.exe`（在 Surface 上也可通过 Prism 运行）；Surface Pro 11 等 Windows on ARM 设备推荐优先运行原生的 `main/build/windows_arm64/How Much of the World Can You Turn Your Back On.exe`。
