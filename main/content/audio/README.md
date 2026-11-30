# TURN 音效素材

约定的录音交付目录是 `main/content/audio/`。根据声音的用途找到下表中的目录，照清单命名，把素材文件放进去。关闭游戏后重新运行「启动试玩」即可导入新音频。已导出的游戏要重新导出才会带上改动。

| 需要替换的声音 | 录音提交位置 |
| --- | --- |
| 通用脚步、挥刀、碰撞、弹反及提示 | [common/](common/README.md) |
| 单独覆盖某一关的声音 | `levels/<关卡 ID>/`，例如 [货舱 02](levels/cargo_hold_02/README.md)、[坠击中庭](levels/galleria/README.md) 和 [回廊实验舱](levels/panopticon/README.md) |
| 人形刀客的专用动作声 | [enemies/mobs/mech_duelist/](enemies/mobs/mech_duelist/README.md) |
| 单轮巡射机甲的专用动作声 | [enemies/mobs/wheel_sentry/](enemies/mobs/wheel_sentry/README.md) |
| 折相的专用动作声 | [enemies/bosses/phase_boss/](enemies/bosses/phase_boss/README.md) |

ARC Sentinel、Shard Phantom 和三号船坞的 Leviathan 使用通用或关卡音效。替换共用文件也会影响其他引用它的单位。Leviathan 的注视预警可通过 `levels/hangar/gaze_alert.wav` 在三号船坞单独替换。各敌人的接入状态见[仓库首页的替换说明](../../../README.md#替换游戏音效)。

每个音效名选一种格式即可。文件名和扩展名用小写，支持 `.wav`、`.ogg`、`.mp3`。游戏优先采用专用录音；对关卡音效会先找该关的录音，再找通用录音。有合成音的项目在缺录音时继续用原音。仅录音的项目在缺文件时保持静音。循环声建议剪好循环接缝。

**例子**　用 `levels/cargo_hold_02/cargo_alarm.wav` 替换货舱警报，用 `common/parry.ogg` 替换通用弹反声。只想修改货舱的弹反声，也可以放在 `levels/cargo_hold_02/parry.ogg`。

关卡 ID 见 [关卡清单](../../core/level_catalog.gd)。项目启动时会把录音收进本地运行资源。提交 `main/content/audio/` 里的原件即可。
