# truck 交付报告

日期：2026-12-01 · 分支 `feat/rooftop-parkour`  
目录：`main/content/levels/rooftop_parkour/src/vehicles/truck/`

## 1. 尺寸与甲板

| 项 | 设计/接口值 | 实测（Runtime 网格合并 AABB） |
|---|---|---|
| 长（Z） | 19.2 m | **19.205 m**：前保险杠拖钩 `z=-9.75` → 尾部推进器热罩箍 `z=+9.455`；主车体 18.9 |
| 宽（X） | 8.9 m | **8.860 m**：含外挂推进器、状态灯与螺栓；货箱/甲板外壳 7.9 |
| 高（甲板顶→车底） | 5.8 m | **5.73 m**：甲板面 `y=0`，喷口壳最低 `y=-5.73`（AABB 最高点 +2.505 为天线，不计入 `height_m`） |
| 可站甲板 | `Vector2(16, 7)` | 甲板板 X `±3.5`、Z `±8.0`，顶面精确 `y=0`，厚 0.32 |
| 根节点 | `Node3D`，scale = 1 | 米制；traffic 乘 `U=1.8281536` |
| 前进方向 | 本地 `-Z` | 驾驶舱/前灯在 `z<0`，尾部推进器在 `z>0` |

推进器（2 台，镜像）：

- 中心 `(±2.9, -1.05, +8.0)`，外壳半径 1.42 m（热罩箍 1.455 m），
  筒体 4.2 m + 喷口 0.53 m，直径约 2.84 m。
- 顶部到甲板底面的垂直净空 **0.73 m**；前缘到货箱尾门 **0.35 m**；
  每台通过 2 根斜撑 + A 臂 + 对角拉杆 + 液压杆连接，外壳与挂架是独立几何。
- 从后视/底部能看到两台完整圆筒；3/4 前视被 16 m 货箱遮挡一台，仅露出一台外壳和两台火焰。

## 2. 三角形

| 项 | tris |
|---|---|
| 主轮廓网格（20 个材质组） | 22,720 |
| 细节组（10 个材质组：螺栓、管线、梯子、细杆、D 环等） | 15,352 |
| 火焰（2 台 × 3 层 funnel） | 1,264 |
| **合计** | **39,336** |

预算 15,000–40,000，满足；LOD1 关闭 10 个细节组 + 2 盏前灯，保留主轮廓与火焰。
LOD0 共 20 个主 MeshInstance + 10 个细节 MeshInstance + 6 个火焰 MeshInstance。

## 3. 材质 / 法线

所有车表均为 `ShaderMaterial`，没有 StandardMaterial3D，也没有纯色面：

| 着色器 | 用途 | 关键做法 |
|---|---|---|
| `truck_paint.gdshader` | 车漆、甲板、危险条纹、橡胶 | `pattern 0..3`：3.6×2.2 m 板缝 + 逐板色差、漆片露出裸金属 + 底漆晕、下部锈蚀、竖向油污、划痕、防滑菱形纹、黑/赭危险条纹、橡胶颗粒；法线贴图 + 程序凹凸 |
| `truck_metal.gdshader` | 裸金属/推进器/喷嘴/底盘 | 拉丝、车削环纹、焊道、铸造污渍、锈斑、油污、喷口附近热变色（straw→blue→soot）；法线贴图 + 程序凹凸 |
| `truck_glass.gdshader` | 驾驶舱玻璃 | 深色高反射、菲涅尔、程序雨珠/流水、灰尘、内舱冷光；法线贴图 |
| `truck_emissive.gdshader` | 前灯/尾灯/示廓灯/状态环 | unshaded HDR、镜片环纹、灯丝噪声、可配置闪烁/相位 |
| `truck_flame.gdshader` | 推进焰 | 3 层加色、顶点噪声撕裂边缘、轴向湍流 + 激波带、多频闪烁、白热内芯→橙红外焰；`power` 控制亮度，节点 `scale.y` 控制长度 |
| `truck_rain.gdshader` | 预览雨丝 | 加色雨线，仅预览使用 |
| `truck_lib.gdshaderinc` | 公共 | hash/value noise/fbm/turbulence、板缝网格、流痕、导数凹凸 |

法线来源：`surface_normal.gd` 运行时生成 **256×256 可平铺切线空间法线贴图**
（滚动钢纹 7/19 周期 + 锤痕 + 铆钉 + 板缝沟槽 → 中心差分 → RGB + mipmap），
`NORMAL_MAP` / `NORMAL_MAP_DEPTH` 接入几何法线；网格由 `mesh_kit.gd` 逐三角形计算
tangent/bitangent，法线贴图真实生效。所有材质的粗糙度、金属度、AO 均由程序噪声与
板缝/锈蚀/油污驱动。

近景细节：货箱 8 块带缝外板/侧、9 根加强筋、铆钉、外露铜管/钢管/管卡/阀门、
检修舱门、散热百叶、后视梯、天线、8+8 个侧示廓灯、4 个甲板角件、4 条绑带、
后门锁杆、推进器热罩箍/6 根纵向肋/14 片涡轮叶片/3 圈喷口格栅/10 片散热鳍、
发光热核与三层火焰。

## 4. 接口自检（实际运行输出）

```
[truck] 39336 tris (15352 detail, 1264 flame), deck 16.0 x 7.0 m, 19.2 x 8.9 x 5.8 m
[truck preview] deck=(0.0, 0.0, 0.0) size=(16.0, 7.0) flames=2 kind=truck cruise=14.0 tris=39336
[truck preview] lod1 hidden detail meshes=10, main meshes=20, engine=0.15
[truck preview] body_aabb=[P: (-4.43, -5.73, -9.75), S: (8.860001, 8.234999, 19.205)] size=(8.860001, 8.234999, 19.205)
```

- `Deck` Marker3D 在原点；`Flames` 有 2 个火焰根（每根 3 层网格）。
- `set_engine(0.15)` / `set_engine(1.0)` 均无错误，火焰长度从 0.69× 到 1.45×。
- `set_lod(1)` 后 10 个细节组隐藏、2 盏前灯关闭；`set_lod(0)` 恢复。
- 全车贴地（甲板）原点、米制、根 scale 1。

## 5. 截图（1600×900，DISPLAY=:10 / 真实 GPU / Forward+）

目录 `/tmp/opencode/rooftop/renders/vehicles/truck/`：

| 文件 | 内容 |
|---|---|
| `01_three_quarter.png` | 3/4 前视：甲板、货箱、驾驶舱、左舷推进器与两台火焰 |
| `02_side.png` | 侧视：全长轮廓、加强筋、梯子、管线、推进器挂架与火焰 |
| `03_rear.png` | 3/4 后视：两台完整外挂推进器、挂架间隙、尾门/尾灯 |
| `04_thrusters.png` | 底部推进器视角：喷口格栅、发光热核、三层火焰、底部悬浮灯 |
| `05_engine_full.png` | `set_engine(1.0)`：满推力火焰 |
| `06_lod1.png` | `set_lod(1)`：细节组/前灯关闭 |
| `07_nozzle_detail.png` | 喷口/热罩/格栅/火焰近景（1600×900） |
| `manifest.json` | 机位、尺寸、三角形数和输出路径 |

已逐张 read 检查：四张主图不是黑屏/纯色；推进器与外壳分离、两台圆筒清楚、比例约
3 m 直径 × 4 m 长；车漆有板缝/锈迹/油污高光，甲板防滑纹/绑带/示廓灯/天线/梯子可见，
火焰有白热内芯、橙色外焰、湍流撕裂边缘；雨/湿地/霓虹反射可见。

## 6. 构建与运行验证

```
cd /dat/projects/gamejam_2612_turn
flock /tmp/opencode/rooftop/build.lock python3 main/tools/prepare_game.py
# -> Prepared 11 scene modules and 797 resources.

cd main
DISPLAY=:10 godot --path . \
  runtime/levels/rooftop_parkour/vehicles/truck/preview.tscn \
  -- --no-mouse-capture --preview-out=/tmp/opencode/rooftop/renders/vehicles/truck
# -> 7/7 PNG, exit 0, no shader/script errors
```

源码引用全部为 `res://rooftop_parkour/src/vehicles/truck/...`；构建后
`runtime/levels/rooftop_parkour/vehicles/truck/...` 正常加载。预览没有依赖
`--rooftop-preview` harness，构建后的 `preview.tscn` 可直接运行。

## 7. 已知约束 / 备注

- 尾部外挂推进器使总宽从 7.9 m 增至 8.86 m；`width_m=8.9` 是含推进器的实际总宽，货箱/甲板仍是 8 m 级。
- 车长 19.2 m 含前保险杠拖钩；主车体（驾驶舱罩→推进器尾缘）18.9 m。
- 前 3/4 视角被 16 m 货箱遮挡一台推进器，这是尾部挂载方案的几何结果；后视和底视清楚显示两台。
- 无碰撞体：由 traffic 的平台字典承载；甲板平台用 `deck_size_m=(16,7)`、高度 `y=0`。
- LOD1 保留火焰和主轮廓，隐藏 10 个细节组及前灯；LOD0 全细节。
- 火焰为橙白（白热内芯 + 橙色外焰），符合“橙白/蓝白”要求；满推力近景喷口中心会 bloom 过曝，属于推进器热核的正常表现。
