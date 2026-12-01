#!/usr/bin/env python3
"""
rooftop_parkour 玩家跳跃极限距离精确数值模拟与可达性测算工具（60Hz）。

严格复刻游戏默认参数与逐帧物理积分逻辑：
  - main/content/levels/shared/src/core/units.gd      (M_PER_UNIT = 0.547)
  - main/content/levels/shared/src/core/params.gd     (全部默认值，真实米)
  - main/content/levels/shared/src/game/player.gd     (二段跳/冲刺触发、SUPPORT_MARGIN、_platform_grace)
  - main/content/characters/vesper/scripts/mech/mech_rig.gd (60Hz 水平/垂直积分顺序、冲刺速度曲线)
  - main/content/characters/vesper/integration/campaign_rig.gd (follow_platform_height 离地检测)
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Dict, List, Optional, Sequence

# ---------------------------------------------------------------------------
# 1. 游戏默认参数（严格取自 units.gd / params.gd / player.gd，禁止修改）
# ---------------------------------------------------------------------------
M_PER_UNIT: float = 0.547
DT: float = 1.0 / 60.0  # 60Hz 固定步长

# 移动（params.gd: 移动）
MOVE_SPEED_M: float = 5.20       # move.speed (m/s)
MOVE_ACCEL_M: float = 26.2       # move.accel (m/s²)
MOVE_DECEL_M: float = 25.2       # move.decel (m/s²)
MOVE_AIR_ACCEL_M: float = 10.5   # move.air_accel (m/s²)
MOVE_AIR_DECEL_M: float = 2.0    # move.air_decel (m/s²)

# 跳跃（params.gd: 跳跃）
JUMP_HEIGHT_M: float = 2.00      # jump.height (m)
JUMP_GRAVITY_M: float = 10.0     # jump.gravity (m/s²)
JUMP_TAKEOFF_TIME: float = 0.10  # jump.takeoff_time (s)
JUMP_LAND_TIME: float = 0.22     # jump.land_time (s)
JUMP_COYOTE_TIME: float = 0.10   # jump.coyote_time (s)
JUMP_BUFFER_TIME: float = 0.12   # jump.buffer_time (s)
JUMP_DOUBLE_JUMP: bool = True    # jump.double_jump (允许 1 次空中二段跳，共 2 次跳跃)

# 冲刺（params.gd: 冲刺）
DASH_DISTANCE_M: float = 3.00    # dash.distance (m)
DASH_DURATION: float = 0.28      # dash.duration (s)
DASH_COOLDOWN: float = 0.80      # dash.cooldown (s)

# 平台边缘宽容（player.gd）
SUPPORT_MARGIN_U: float = 0.6    # player.gd:897 SUPPORT_MARGIN (世界单位)
PLATFORM_GRACE_S: float = 0.16   # player.gd:248 _platform_grace (s)
LAND_SNAP_TOL_U: float = 0.10    # player.gd:907 rig.position.y >= top - 0.10 (世界单位)


def to_units(meters: float) -> float:
    return meters / M_PER_UNIT


def to_meters(units: float) -> float:
    return units * M_PER_UNIT


def jump_velocity_u() -> float:
    """params.gd:416 jump_velocity() -> sqrt(max(0.001, 2 * grav_u * height_u))"""
    return math.sqrt(max(0.001, 2.0 * to_units(JUMP_GRAVITY_M) * to_units(JUMP_HEIGHT_M)))


def jump_velocity_m() -> float:
    return to_meters(jump_velocity_u())


def _move_toward(current: float, target: float, max_delta: float) -> float:
    if abs(target - current) <= max_delta:
        return target
    return current + math.copysign(max_delta, target - current)


@dataclass
class SimResult:
    reached: bool
    horiz_u: float
    horiz_m: float
    end_y_u: float
    end_y_m: float
    peak_y_u: float
    peak_y_m: float
    air_time_s: float
    air_frames: int
    dj_frame: Optional[int]
    dash_frame: Optional[int]
    sequence: str


def simulate_air_jump(
    delta_y_m: float,
    dj_frame: Optional[int],
    dash_frame: Optional[int],
    initial_speed_m: float = MOVE_SPEED_M,
    include_takeoff: bool = False,
    max_steps: int = 600,
    sequence_label: str = "custom",
) -> SimResult:
    """
    严格按 60Hz（dt = 1/60）在 Godot 世界单位下复刻 player.gd + mech_rig.gd 积分。

    坐标约定：
      - 起跳离地瞬间位置为 (x=0, y=0)，已处于全速前跑 _vel_h = move_speed_u。
      - 若 include_takeoff=False（默认，用于两点间纯净空中可达测算）：
        第 0 帧即进入 AIR（jump_state="AIR", vertical_velocity=jump_vel_u）。
      - 若 include_takeoff=True：
        从按下空格进入 TAKEOFF（0.10s = 6 帧）开始积分，包含起跳前摇水平滑行。
      - 落地判定：与 mech_rig.gd:339 对齐，当在下降过程中 position.y <= delta_y_u 且曾达到 >= delta_y_u 时落地；
        并对最后一帧做线性交点插值，避免多算半帧超调。
    """
    dt = DT
    move_speed_u = to_units(MOVE_SPEED_M)
    accel_u = to_units(MOVE_ACCEL_M)
    decel_u = to_units(MOVE_DECEL_M)
    air_accel_u = to_units(MOVE_AIR_ACCEL_M)
    air_decel_u = to_units(MOVE_AIR_DECEL_M)
    grav_u = to_units(JUMP_GRAVITY_M)
    jvel_u = jump_velocity_u()
    dash_dist_u = to_units(DASH_DISTANCE_M)
    dash_dur = DASH_DURATION
    dash_cd_val = DASH_COOLDOWN
    target_y_u = to_units(delta_y_m)

    pos_x = 0.0
    pos_y = 0.0
    vel_h = to_units(initial_speed_m)
    move_cmd = move_speed_u

    if include_takeoff:
        jump_state = "TAKEOFF"
        jump_t = 0.0
        vert_vel = 0.0
    else:
        jump_state = "AIR"
        jump_t = 0.0
        vert_vel = jvel_u

    air_jumps = 0
    air_frames = 0
    air_time = 0.0
    dash_time = 0.0
    dash_cooldown = 0.0
    peak_y = 0.0
    ever_cleared_target = (pos_y >= target_y_u)
    reached = False

    for _ in range(max_steps):
        # ---------------- 1. player.gd 输入触发（在 rig.advance(dt) 之前）
        if jump_state == "AIR":
            if dj_frame is not None and air_frames == dj_frame and JUMP_DOUBLE_JUMP and air_jumps < 1:
                air_jumps += 1
                vert_vel = jvel_u
                jump_state = "AIR"
                jump_t = 0.0
            if dash_frame is not None and air_frames == dash_frame and dash_cooldown <= 0.0:
                dash_time = dash_dur
                dash_cooldown = dash_cd_val

        # ---------------- 2. mech_rig.gd:advance(dt)
        dash_cooldown = max(0.0, dash_cooldown - dt)

        # 2a. _advance_jump(dt)（辛欧拉：先更新速度，再更新位置）
        prev_y = pos_y
        if jump_state == "TAKEOFF":
            jump_t += dt
            if jump_t >= JUMP_TAKEOFF_TIME:
                jump_state = "AIR"
                jump_t = 0.0
                vert_vel = jvel_u
                air_time = 0.0
        elif jump_state == "AIR":
            air_time += dt
            air_frames += 1
            vert_vel -= grav_u * dt
            pos_y += vert_vel * dt
            if pos_y > peak_y:
                peak_y = pos_y
            if pos_y >= target_y_u:
                ever_cleared_target = True

        # 2b. 水平速度更新（mech_rig.gd:399-412）
        in_air = (jump_state == "AIR")
        moving = abs(move_cmd) > 0.05
        if dash_time <= 0.0:
            accel = accel_u
            if not moving:
                accel = air_decel_u if in_air else decel_u
            elif in_air:
                accel = air_accel_u
            vel_h = _move_toward(vel_h, move_cmd, accel * dt)

        # 2c. 水平位移与冲刺曲线（mech_rig.gd:446-465）
        if dash_time > 0.0:
            dash_t = 1.0 - dash_time / max(dash_dur, 0.01)
            dash_speed = (
                move_speed_u
                + max(dash_dist_u / max(dash_dur, 0.01) - move_speed_u, 0.0)
                * 3.0
                * ((1.0 - dash_t) ** 2)
            )
            dash_step = min(dt, dash_time)
            step_dx = dash_speed * dash_step
            pos_x += step_dx
            vel_h = dash_speed
            dash_time = max(0.0, dash_time - dash_step)
        else:
            step_dx = vel_h * dt
            pos_x += step_dx

        # 2d. 落地检测（mech_rig.gd:339）
        if jump_state == "AIR" and vert_vel < 0.0 and pos_y <= target_y_u:
            if ever_cleared_target:
                if prev_y > target_y_u and (prev_y - pos_y) > 1e-9:
                    frac = (prev_y - target_y_u) / (prev_y - pos_y)
                    pos_x -= step_dx * (1.0 - frac)
                    air_time -= dt * (1.0 - frac)
                pos_y = target_y_u
                reached = True
                break
            else:
                if dj_frame is None or air_jumps >= 1 or air_frames > dj_frame:
                    break

        if jump_state == "AIR" and pos_y < min(0.0, target_y_u) - to_units(20.0):
            break

    return SimResult(
        reached=reached,
        horiz_u=pos_x if reached else 0.0,
        horiz_m=to_meters(pos_x) if reached else 0.0,
        end_y_u=pos_y,
        end_y_m=to_meters(pos_y),
        peak_y_u=peak_y,
        peak_y_m=to_meters(peak_y),
        air_time_s=air_time,
        air_frames=air_frames,
        dj_frame=dj_frame,
        dash_frame=dash_frame,
        sequence=sequence_label,
    )


def _single_jump_apex_frame() -> int:
    """第一段跳到达最高点（vertical_velocity <= 0）的帧号。"""
    grav_u = to_units(JUMP_GRAVITY_M)
    v = jump_velocity_u()
    frame = 0
    while v > 0.0:
        v -= grav_u * DT
        frame += 1
    return frame


APEX_FRAME: int = _single_jump_apex_frame()      # 38 帧 (0.6333 s)
DASH_FRAMES: int = math.ceil(DASH_DURATION / DT) # 17 帧 (0.2833 s)


def max_horizontal_reach(
    delta_y_m: float,
    sequence: str = "optimal",
    return_details: bool = False,
) -> float | SimResult:
    """
    求指定动作顺序在高度差 delta_y_m 下的最大水平可达距离（全速起跑 + 2段跳 + 1次冲刺）。

    可选 sequence：
      - "jump_dash_immediate_dj": 跳 → 立即冲刺 → 冲刺结束立刻二段跳（快节奏连按）
      - "jump_dash_apex_dj":      跳 → 冲刺 → 第一跳最高点二段跳（自然流畅跑酷基准）
      - "jump_apex_dj_dash":      跳 → 第一跳最高点二段跳 → 二段跳后冲刺（标准最高点二段跳+冲刺）
      - "jump_dash_dj":           跳 → 冲刺 → 冲刺后最优时机二段跳（含延迟二段跳）
      - "optimal":                全合法 (dj_frame, dash_frame) 理论物理最大水平距离
      - "single_jump_only":       仅单跳（对照）
      - "double_jump_apex_only":  仅最高点二段跳无冲刺（对照）
    """
    best: Optional[SimResult] = None

    def consider(res: SimResult) -> None:
        nonlocal best
        if res.reached and (best is None or res.horiz_m > best.horiz_m):
            best = res

    if sequence == "single_jump_only":
        consider(simulate_air_jump(delta_y_m, dj_frame=None, dash_frame=None, sequence_label=sequence))

    elif sequence == "double_jump_apex_only":
        consider(simulate_air_jump(delta_y_m, dj_frame=APEX_FRAME, dash_frame=None, sequence_label=sequence))

    elif sequence == "jump_dash_immediate_dj":
        # 跳 -> 第 1 帧冲刺 -> 冲刺结束立刻二段跳（t = 0.30s）
        consider(simulate_air_jump(delta_y_m, dj_frame=DASH_FRAMES + 1, dash_frame=1, sequence_label=sequence))

    elif sequence == "jump_dash_apex_dj":
        # 跳 -> 第 1 帧冲刺 -> 最高点精确帧二段跳（t = 0.633s）
        consider(simulate_air_jump(delta_y_m, dj_frame=APEX_FRAME, dash_frame=1, sequence_label=sequence))

    elif sequence == "jump_apex_dj_dash":
        # 跳 -> 最高点精确帧二段跳 -> 二段跳后冲刺
        for dash in (APEX_FRAME + 1, APEX_FRAME + 10, APEX_FRAME + 20):
            consider(simulate_air_jump(delta_y_m, dj_frame=APEX_FRAME, dash_frame=dash, sequence_label=sequence))

    elif sequence == "jump_dash_dj":
        # 跳 -> 冲刺 -> 冲刺后任意时机二段跳（含延迟二段跳）
        for dj in range(DASH_FRAMES, 240):
            consider(simulate_air_jump(delta_y_m, dj_frame=dj, dash_frame=1, sequence_label=sequence))

    elif sequence == "optimal":
        # 1 次冲刺 + 1 次空中二段跳的全局最大水平距离
        for dj in range(1, 240):
            for dash in (0, 1, dj, dj + 1):
                consider(simulate_air_jump(delta_y_m, dj_frame=dj, dash_frame=dash, sequence_label=sequence))
    else:
        raise ValueError(f"Unknown sequence: {sequence}")

    if best is None:
        best = SimResult(
            reached=False,
            horiz_u=0.0,
            horiz_m=0.0,
            end_y_u=0.0,
            end_y_m=0.0,
            peak_y_u=0.0,
            peak_y_m=0.0,
            air_time_s=0.0,
            air_frames=0,
            dj_frame=None,
            dash_frame=None,
            sequence=sequence,
        )

    return best if return_details else best.horiz_m


def can_jump_between(
    p1: Sequence[float],
    p2: Sequence[float],
    margin_m: float = 2.0,
    coords_in_units: bool = False,
    sequence: str = "jump_dash_apex_dj",
) -> Dict[str, object]:
    """
    通用三维点间可达性判定（全速起跑 + 空中2次跳跃 + 1次冲刺）。

    参数：
      - p1, p2: 三维坐标 (x, y, z)
      - margin_m: 安全容差（默认 2.0 m）
      - coords_in_units: True 表示输入为 Godot 世界单位 (u)，False 表示真实米 (m)
      - sequence: 默认 "jump_dash_apex_dj"（自然流畅的 跳→冲刺→最高点二段跳，不要求极限卡帧延迟二段跳）；
                  也可传 "optimal" 测理论物理极限。
    """
    dx = float(p2[0]) - float(p1[0])
    dy = float(p2[1]) - float(p1[1])
    dz = float(p2[2]) - float(p1[2])

    if coords_in_units:
        horiz_u = math.hypot(dx, dz)
        horiz_m = to_meters(horiz_u)
        delta_y_u = dy
        delta_y_m = to_meters(dy)
    else:
        horiz_m = math.hypot(dx, dz)
        horiz_u = to_units(horiz_m)
        delta_y_m = dy
        delta_y_u = to_units(dy)

    detail = max_horizontal_reach(delta_y_m, sequence=sequence, return_details=True)
    assert isinstance(detail, SimResult)
    max_m = detail.horiz_m if detail.reached else 0.0
    max_u = to_units(max_m)
    target_m = max(0.0, max_m - margin_m) if detail.reached else 0.0
    target_u = to_units(target_m)
    surplus_m = max_m - horiz_m if detail.reached else -horiz_m
    margin_surplus_m = target_m - horiz_m if detail.reached else -horiz_m

    return {
        "reachable": bool(detail.reached and horiz_m <= max_m - margin_m),
        "reachable_raw": bool(detail.reached and horiz_m <= max_m),
        "horiz_dist_m": horiz_m,
        "horiz_dist_u": horiz_u,
        "delta_y_m": delta_y_m,
        "delta_y_u": delta_y_u,
        "max_reach_m": max_m,
        "max_reach_u": max_u,
        "target_reach_m": target_m,
        "target_reach_u": target_u,
        "surplus_m": surplus_m,
        "surplus_u": to_units(surplus_m),
        "margin_surplus_m": margin_surplus_m,
        "margin_m": margin_m,
        "air_time_s": detail.air_time_s,
        "peak_y_m": detail.peak_y_m,
        "sequence": sequence,
    }


def _print_report() -> None:
    print("=" * 96)
    print("  ROOFTOP PARKOUR 跳跃物理精确测算报告 (60Hz 严格复刻 mech_rig.gd + player.gd)")
    print("=" * 96)

    print("\n[1] 核心默认参数核对（来源：units.gd / params.gd / player.gd）")
    print(f"  M_PER_UNIT          = {M_PER_UNIT:.3f} m/u  (1 m = {to_units(1.0):.4f} u)")
    print(f"  move.speed          = {MOVE_SPEED_M:.2f} m/s  ({to_units(MOVE_SPEED_M):.4f} u/s)")
    print(f"  move.accel / decel  = {MOVE_ACCEL_M:.1f} / {MOVE_DECEL_M:.1f} m/s²  ({to_units(MOVE_ACCEL_M):.2f} / {to_units(MOVE_DECEL_M):.2f} u/s²)")
    print(f"  air_accel / decel   = {MOVE_AIR_ACCEL_M:.1f} / {MOVE_AIR_DECEL_M:.1f} m/s²  ({to_units(MOVE_AIR_ACCEL_M):.2f} / {to_units(MOVE_AIR_DECEL_M):.2f} u/s²)")
    print(f"  jump.height         = {JUMP_HEIGHT_M:.2f} m    ({to_units(JUMP_HEIGHT_M):.4f} u)")
    print(f"  jump.gravity        = {JUMP_GRAVITY_M:.1f} m/s² ({to_units(JUMP_GRAVITY_M):.4f} u/s²)")
    print(f"  jump_velocity()     = {jump_velocity_m():.4f} m/s ({jump_velocity_u():.4f} u/s)  [sqrt(2*g*h)]")
    print(f"  jump.takeoff_time   = {JUMP_TAKEOFF_TIME:.2f} s    (前摇滑行 +{MOVE_SPEED_M * JUMP_TAKEOFF_TIME:.3f} m / +{to_units(MOVE_SPEED_M * JUMP_TAKEOFF_TIME):.3f} u)")
    print(f"  jump.coyote_time    = {JUMP_COYOTE_TIME:.2f} s    | jump.double_jump = {JUMP_DOUBLE_JUMP} (air_jumps < 1)")
    print(f"  dash.distance       = {DASH_DISTANCE_M:.2f} m    ({to_units(DASH_DISTANCE_M):.4f} u)")
    print(f"  dash.duration       = {DASH_DURATION:.2f} s    ({DASH_FRAMES} 帧 @60Hz) | dash.cooldown = {DASH_COOLDOWN:.2f} s")
    print(f"  SUPPORT_MARGIN      = {to_meters(SUPPORT_MARGIN_U):.4f} m ({SUPPORT_MARGIN_U:.2f} u/侧，双侧 +{to_meters(2 * SUPPORT_MARGIN_U):.4f} m)")
    print(f"  _platform_grace     = {PLATFORM_GRACE_S:.2f} s    (离沿宽容 +{MOVE_SPEED_M * PLATFORM_GRACE_S:.3f} m / +{to_units(MOVE_SPEED_M * PLATFORM_GRACE_S):.3f} u)")

    single = simulate_air_jump(0.0, dj_frame=None, dash_frame=None, sequence_label="single")
    dj_no_dash = max_horizontal_reach(0.0, sequence="double_jump_apex_only", return_details=True)
    dj_with_dash = max_horizontal_reach(0.0, sequence="jump_dash_apex_dj", return_details=True)
    assert isinstance(dj_no_dash, SimResult) and isinstance(dj_with_dash, SimResult)
    dash_net_60hz = dj_with_dash.horiz_m - dj_no_dash.horiz_m
    dash_net_analytic = DASH_DISTANCE_M - MOVE_SPEED_M * DASH_DURATION

    print("\n[2] 60Hz 离散积分 vs 解析公式核对")
    print(f"  单跳最高点: 解析 = {JUMP_HEIGHT_M:.4f} m, 60Hz 辛欧拉 = {single.peak_y_m:.4f} m ({single.peak_y_u:.4f} u), 滞空 = {single.air_time_s:.4f} s, 水平 = {single.horiz_m:.4f} m ({single.horiz_u:.4f} u)")
    print(f"  单跳最高点帧号: APEX_FRAME = {APEX_FRAME} ({APEX_FRAME * DT:.4f} s)")
    print(f"  二段跳最高点(最高点起二段): {dj_with_dash.peak_y_m:.4f} m ({dj_with_dash.peak_y_u:.4f} u) [解析 4.0000 m]")
    print(f"  冲刺净增水平距离(同为最高点二段跳): 解析 = {dash_net_analytic:.4f} m, 60Hz 实测 = {dash_net_60hz:.4f} m ({to_units(dash_net_60hz):.4f} u)")
    print(f"    (注：因 60Hz 左矩形积分采样 dash_t=0 峰值速度 21.74 m/s，60Hz 冲刺实测比解析略高 +{dash_net_60hz - dash_net_analytic:.4f} m)")

    def print_table(title: str, dys: List[float]) -> None:
        print(f"\n[{title}]")
        hdr = (
            f"{'delta_y':>8} | "
            f"{'跳→冲→立二段(m/u)':>18} | "
            f"{'跳→冲→顶二段(m/u)':>18} | {'-2m容差(m/u)':>16} | "
            f"{'跳→顶二段→冲(m/u)':>18} | "
            f"{'极限延迟二段(m/u)':>18} | {'-2m容差(m/u)':>16}"
        )
        print(hdr)
        print("-" * len(hdr))
        for dy in dys:
            r_im = max_horizontal_reach(dy, "jump_dash_immediate_dj", return_details=True)
            r_da = max_horizontal_reach(dy, "jump_dash_apex_dj", return_details=True)
            r_ad = max_horizontal_reach(dy, "jump_apex_dj_dash", return_details=True)
            r_opt = max_horizontal_reach(dy, "optimal", return_details=True)
            assert (
                isinstance(r_im, SimResult)
                and isinstance(r_da, SimResult)
                and isinstance(r_ad, SimResult)
                and isinstance(r_opt, SimResult)
            )
            da_t = max(0.0, r_da.horiz_m - 2.0)
            opt_t = max(0.0, r_opt.horiz_m - 2.0)
            print(
                f"{dy:+6.1f} m | "
                f"{r_im.horiz_m:5.2f}m / {r_im.horiz_u:5.2f}u | "
                f"{r_da.horiz_m:5.2f}m / {r_da.horiz_u:5.2f}u | "
                f"{da_t:5.2f}m / {to_units(da_t):5.2f}u | "
                f"{r_ad.horiz_m:5.2f}m / {r_ad.horiz_u:5.2f}u | "
                f"{r_opt.horiz_m:5.2f}m / {r_opt.horiz_u:5.2f}u | "
                f"{opt_t:5.2f}m / {to_units(opt_t):5.2f}u"
            )

    print_table("3. 第 1 跳：第一栋楼顶 → 第二栋楼停车坪 (delta_y = -5.0 m)", [-5.0])
    print_table("4. 第 2 跳：停车坪 → 连廊 (略微上升)", [0.5, 1.0, 1.5, 2.0])
    print_table("5. 第 3 跳：连廊 → 第三栋楼/窄长楼顶 (齐平或略微上升)", [0.0, 0.5, 1.0, 1.5])
    print_table("6. 下落参考表：桥下车流与车流间跳跃", [-2.0, -3.0, -4.0, -6.0, -8.0])

    print("\n[7] 第 1 跳 (delta_y = -5.0 m) 四种动作节奏明细")
    for label, seq in [
        ("跳→冲刺→立刻二段跳 (快节奏)", "jump_dash_immediate_dj"),
        ("跳→冲刺→最高点二段跳 (自然推荐基准)", "jump_dash_apex_dj"),
        ("跳→最高点二段跳→冲刺 (等价自然节奏)", "jump_apex_dj_dash"),
        ("跳→冲刺→极限延迟二段跳 (理论物理最大)", "optimal"),
    ]:
        r = max_horizontal_reach(-5.0, sequence=seq, return_details=True)
        assert isinstance(r, SimResult)
        t_m = r.horiz_m - 2.0
        print(
            f"  {label:38s}: D_max = {r.horiz_m:6.3f} m ({r.horiz_u:6.2f} u), "
            f"D_target(-2m) = {t_m:6.3f} m ({to_units(t_m):6.2f} u), "
            f"air = {r.air_time_s:.3f}s, dj@{r.dj_frame * DT:.2f}s, dash@{r.dash_frame * DT:.2f}s"
        )

    print("\n[8] can_jump_between() 推荐 3 段跳跃验证 (margin_m = 2.0, 基准=跳→冲→顶二段)")
    j1 = can_jump_between((0.0, 0.0, 0.0), (0.0, -5.0, -13.0), margin_m=2.0, sequence="jump_dash_apex_dj")
    j2 = can_jump_between((0.0, -5.0, 0.0), (0.0, -4.0, -10.0), margin_m=2.0, sequence="jump_dash_apex_dj")
    j3 = can_jump_between((0.0, -4.0, 0.0), (0.0, -3.5, -10.4), margin_m=2.0, sequence="jump_dash_apex_dj")
    for name, res in [
        ("Jump 1 (Δy=-5.0m, D=13.0m)", j1),
        ("Jump 2 (Δy=+1.0m, D=10.0m)", j2),
        ("Jump 3 (Δy=+0.5m, D=10.4m)", j3),
    ]:
        print(
            f"  {name}: reachable={res['reachable']} | "
            f"dist={res['horiz_dist_m']:.2f}m ({res['horiz_dist_u']:.2f}u) | "
            f"max={res['max_reach_m']:.2f}m ({res['max_reach_u']:.2f}u) | "
            f"surplus={res['surplus_m']:+.2f}m (margin_surplus={res['margin_surplus_m']:+.2f}m)"
        )


if __name__ == "__main__":
    _print_report()
