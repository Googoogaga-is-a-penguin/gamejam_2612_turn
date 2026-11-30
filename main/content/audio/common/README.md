# 通用音效

把录音放在本目录即可替换所有使用该声音的关卡。要只改某一关，把同名文件放进该关的 `levels/<关卡 ID>/` 目录。表中用 WAV 举例，也支持使用同名 OGG 或 MP3。

| 文件名 | 对应声音 |
| --- | --- |
| `step.wav` | 脚步 |
| `swing_light.wav`、`swing_heavy.wav` | 轻挥刀、重挥刀 |
| `hit.wav` | 命中 |
| `clang.wav` | 金属碰撞，包括刀刃碰墙 |
| `parry.wav` | 格挡弹反 |
| `slam.wav` | 重砸和冲击 |
| `death.wav`、`player_death.wav` | 通用敌人、主角的击倒声 |
| `chime.wav`、`ping.wav` | 提示音 |
| `gaze_alert.wav` | 三号船坞的注视预警，也用于该关演出 |
| `laser.wav` | 通用激光声 |
| `arrow_whistle.wav`、`arrow_hit.wav` | 投射物飞行、命中 |
| `shuriken_fly.wav` | 相位投射物飞行 |
| `qi.wav`、`qi_loop.wav` | 能量音和循环能量音 |
| `sentry_charge.wav`、`sentry_break.wav` | 巡射机甲蓄力、甲片崩裂的通用回退音 |

脚步和挥刀等通用音效有时也由敌人使用。三个已接入专用录音的敌人优先使用 [各自的音效目录](../README.md)。
