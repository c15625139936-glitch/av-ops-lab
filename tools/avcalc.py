#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
avcalc.py —— av-ops-lab 容量与成本测算器

零依赖：只用 Python 标准库，自带一个够用的 YAML 子集解析器。
用途：把「业务量」翻译成「资源量」和「钱」，这是音视频售前的基本功。

用法：
  python3 tools/avcalc.py                 # 测算全部场景
  python3 tools/avcalc.py short_video     # 只算一个场景
  python3 tools/avcalc.py --json          # 输出 JSON，便于二次处理
  python3 tools/avcalc.py --dump          # 只打印解析后的配置，验证 YAML 是否读对
"""

import json
import sys
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROFILE = os.path.join(ROOT, "av-profile.yaml")


# ============================================================
# 一个够用的 YAML 子集解析器
# 支持：注释(#)、嵌套字典(2空格缩进)、标量、行内列表 [a, b, c]
# 不支持：多行字符串、锚点、多行列表块 —— 本项目不需要
# ============================================================
def _strip_comment(s):
    out, quote = [], None
    for ch in s:
        if quote:
            out.append(ch)
            if ch == quote:
                quote = None
        elif ch in "'\"":
            quote = ch
            out.append(ch)
        elif ch == "#":
            break
        else:
            out.append(ch)
    return "".join(out).rstrip()


def _scalar(v):
    v = v.strip()
    if v == "":
        return ""
    if v.startswith("[") and v.endswith("]"):
        inner = v[1:-1].strip()
        if not inner:
            return []
        return [_scalar(x) for x in inner.split(",")]
    if v.lower() in ("true", "yes"):
        return True
    if v.lower() in ("false", "no"):
        return False
    try:
        return int(v)
    except ValueError:
        pass
    try:
        return float(v)
    except ValueError:
        pass
    return v.strip("'\"")


def load_yaml(path):
    data = {}
    stack = [(-1, data)]
    with open(path, encoding="utf-8") as f:
        for raw in f:
            line = raw.rstrip("\n")
            stripped = _strip_comment(line)
            if not stripped.strip():
                continue
            indent = len(stripped) - len(stripped.lstrip(" "))
            content = stripped.strip()
            if ":" not in content:
                continue
            key, _, val = content.partition(":")
            key = key.strip()
            val = val.strip()
            while len(stack) > 1 and stack[-1][0] >= indent:
                stack.pop()
            parent = stack[-1][1]
            if val == "":
                child = {}
                parent[key] = child
                stack.append((indent, child))
            else:
                parent[key] = _scalar(val)
    return data


# ============================================================
# 基础换算
# ============================================================
def gb_of(bitrate_mbps, seconds):
    """体积(GB) = 码率(Mbps) x 秒 / 8 / 1024"""
    return bitrate_mbps * seconds / 8.0 / 1024.0


def money(x):
    return round(x, 4)


# ============================================================
# 场景一：短视频 UGC（云点播）
# ============================================================
def calc_short_video(s, p):
    minutes = s["monthly_uploads"] * s["avg_duration_s"] / 60.0
    transcode = 0.0
    size_one_video = 0.0
    for br, price in zip(s["ladders"], s["ladder_prices"]):
        transcode += minutes * price
        size_one_video += gb_of(br, s["avg_duration_s"])
    new_gb = s["monthly_uploads"] * size_one_video
    stored_gb = new_gb * s["retention_months"]
    storage = stored_gb * p["vod_storage"]
    cdn_gb = s["monthly_plays"] * gb_of(s["play_bitrate"], s["avg_watch_s"])
    cdn = cdn_gb * p["css_traffic"]
    return {
        "场景": s["name"],
        "产品": s["product"],
        "月转码时长(min)": round(minutes, 1),
        "单条视频三档合计(GB)": round(size_one_video, 4),
        "月新增存储(GB)": round(new_gb, 2),
        "稳态存储量(GB)": round(stored_gb, 2),
        "月播放流量(GB)": round(cdn_gb, 2),
        "转码费(元)": money(transcode),
        "存储费(元)": money(storage),
        "流量费(元)": money(cdn),
        "合计(元/月)": money(transcode + storage + cdn),
    }


# ============================================================
# TRTC 通用算法（场景二、四共用）
# ============================================================
def _calc_trtc(name, product, minutes, grade, cloud_record, p):
    deduct = {"audio": p["deduct_audio"], "hd": p["deduct_hd"], "fhd": p["deduct_fhd"]}[grade]
    unit = {"audio": p["trtc_audio"], "hd": p["trtc_hd"], "fhd": p["trtc_fhd"]}[grade]
    deduct_minutes = minutes * deduct
    free_actual = p["trtc_free_minutes"] / float(deduct)
    over_actual = max(0.0, minutes - free_actual)
    cost = over_actual * unit
    return {
        "场景": name,
        "产品": product,
        "档位": grade,
        "月音视频分钟数": round(minutes, 1),
        "折算免费包抵扣(min)": round(deduct_minutes, 1),
        "免费额度可撑实际时长(min)": round(free_actual, 1),
        "超量分钟数": round(over_actual, 1),
        "超量费用(元)": money(cost),
        "云端录制": "是" if cloud_record else "否",
        "合计(元/月)": money(cost),
    }


def calc_online_edu(s, p):
    minutes = s["daily_classes"] * s["duration_min"] * s["persons"] * 30
    return _calc_trtc(s["name"], s["product"], minutes, s["grade"], s["cloud_record"], p)


def calc_video_conf(s, p):
    minutes = s["daily_meetings"] * s["duration_min"] * s["persons"] * 30
    return _calc_trtc(s["name"], s["product"], minutes, s["grade"], s["cloud_record"], p)


# ============================================================
# 场景三：直播带货（云直播）
# ============================================================
def calc_live_commerce(s, p):
    hours = s["daily_sessions"] * s["session_min"] * 30 / 60.0
    traffic_gb = hours * 3600 * s["avg_concurrent"] * gb_of(s["bitrate"], 1)
    traffic_cost = traffic_gb * p["css_traffic"]
    transcode_min = hours * 60 * s["transcode_streams"]
    transcode_cost = transcode_min * p["css_transcode"]
    peak_mbps = s["avg_concurrent"] * s["bitrate"]
    return {
        "场景": s["name"],
        "产品": s["product"],
        "月直播时长(h)": round(hours, 1),
        "峰值带宽(Mbps)": round(peak_mbps, 1),
        "月分发流量(GB)": round(traffic_gb, 1),
        "月转码时长(min)": round(transcode_min, 1),
        "流量费(元)": money(traffic_cost),
        "转码费(元)": money(transcode_cost),
        "合计(元/月)": money(traffic_cost + transcode_cost),
    }


CALC = {
    "short_video": calc_short_video,
    "online_edu": calc_online_edu,
    "live_commerce": calc_live_commerce,
    "video_conf": calc_video_conf,
}


# ============================================================
# 输出
# ============================================================
def render(rows):
    for row in rows:
        print("-" * 52)
        width = max(len(k) for k in row)
        for k, v in row.items():
            print("  %-*s : %s" % (width, k, v))
    print("-" * 52)
    total = sum(r["合计(元/月)"] for r in rows)
    print("  %-*s : %s" % (max(len(k) for r in rows for k in r), "四个场景合计(元/月)", round(total, 2)))
    print()


def main():
    args = [a for a in sys.argv[1:]]
    profile = load_yaml(PROFILE)
    p = profile["pricing"]
    scenarios = profile["scenarios"]

    if "--dump" in args:
        print(json.dumps(profile, ensure_ascii=False, indent=2))
        return

    want = [a for a in args if not a.startswith("--")]
    if want:
        missing = [w for w in want if w not in scenarios]
        if missing:
            print("未知场景: %s\n可用: %s" % (", ".join(missing), ", ".join(scenarios)))
            sys.exit(1)
        keys = want
    else:
        keys = list(scenarios.keys())

    rows = [CALC[k](scenarios[k], p) for k in keys]

    if "--json" in args:
        print(json.dumps(rows, ensure_ascii=False, indent=2))
    else:
        render(rows)


if __name__ == "__main__":
    main()
