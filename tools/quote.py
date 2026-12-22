#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
quote.py —— 把测算结果翻译成一张「客户能看懂的报价单」

和 avcalc.py 的分工：
  avcalc.py 回答「要花多少钱」（技术视角，按场景罗列明细）
  quote.py  回答「钱分几笔、哪笔能承诺、哪笔能省」（商务视角，按客户视角归类）

用法：
  python3 tools/quote.py              # 出报价单
  python3 tools/quote.py --opt        # 追加三条优化杠杆的测算
  python3 tools/quote.py --json       # JSON 输出，便于二次处理

报价单的四栏，是本阶段唯一要背下来的结构：
  处理（生产侧）  按输出时长/分钟计，开播前能算死 —— 可承诺
  存储           按月/GB 计，随保留策略线性增长 —— 可承诺
  分发（分发侧）  随观众数线性膨胀 —— 不可承诺，必须留风险条款
  一次性         开通/迁移/联调，本方案为 0，但要显式写"另计"
"""

import json
import os
import sys
import importlib.util

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# 复用 avcalc 的 YAML 解析器与四个场景算法，避免同一套算法写两遍（写两遍必然对不上）
_spec = importlib.util.spec_from_file_location("avcalc", os.path.join(ROOT, "tools", "avcalc.py"))
avcalc = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(avcalc)


def r2(x):
    return round(x, 2)


def build(p, s):
    """把四个场景拆成 处理 / 存储 / 分发 三栏。"""
    sv = avcalc.calc_short_video(s["short_video"], p)
    edu = avcalc.calc_online_edu(s["online_edu"], p)
    conf = avcalc.calc_video_conf(s["video_conf"], p)
    live = avcalc.calc_live_commerce(s["live_commerce"], p)

    live_delivery = r2(live["合计(元/月)"] - live["转码费(元)"])

    rows = [
        {
            "场景": "短视频 UGC（云点播）",
            "处理": sv["转码费(元)"],
            "存储": sv["存储费(元)"],
            "分发": sv["流量费(元)"],
            "小计": sv["合计(元/月)"],
            "_detail": "月转码 %s min / 稳态存储 %s GB / 月播放 %s GB"
            % (sv["月转码时长(min)"], sv["稳态存储量(GB)"], sv["月播放流量(GB)"]),
        },
        {
            "场景": "在线教育 1v1（TRTC·高清）",
            "处理": edu["超量费用(元)"],
            "存储": 0.0,
            "分发": 0.0,
            "小计": edu["合计(元/月)"],
            "_detail": "月音视频 %s min，超出免费包 %s min"
            % (edu["月音视频分钟数"], edu["超量分钟数"]),
        },
        {
            "场景": "直播带货（云直播·按流量）",
            "处理": live["转码费(元)"],
            "存储": 0.0,
            "分发": live_delivery,
            "小计": live["合计(元/月)"],
            "_detail": "峰值 %s Mbps / 月 %s GB / %s"
            % (live["峰值带宽(Mbps)"], live["月分发流量(GB)"], live["推荐计费方式"]),
        },
        {
            "场景": "企业视频会议（TRTC·高清）",
            "处理": conf["超量费用(元)"],
            "存储": 0.0,
            "分发": 0.0,
            "小计": conf["合计(元/月)"],
            "_detail": "月音视频 %s min，超出免费包 %s min"
            % (conf["月音视频分钟数"], conf["超量分钟数"]),
        },
    ]

    total_processing = r2(sum(r["处理"] for r in rows))
    total_storage = r2(sum(r["存储"] for r in rows))
    total_delivery = r2(sum(r["分发"] for r in rows))
    total = r2(total_processing + total_storage + total_delivery)

    ctx = {
        "rows": rows,
        "处理": total_processing,
        "存储": total_storage,
        "分发": total_delivery,
        "合计": total,
        "_sv": sv,
        "_live": live,
        "_edu": edu,
    }
    return ctx


def render(c):
    w = 26
    line = "─" * 66
    print("")
    print("═" * 66)
    print("  音视频整体方案报价单（月度经常性费用 MRR）")
    print("═" * 66)
    print("  %-*s %10s %10s %10s %10s" % (w, "业务场景", "处理", "存储", "分发", "小计"))
    print(line)
    for r in c["rows"]:
        print("  %-*s %10.2f %10.2f %10.2f %10.2f"
              % (w, r["场景"], r["处理"], r["存储"], r["分发"], r["小计"]))
        print("  %-*s %s" % (w, "", r["_detail"]))
    print(line)
    print("  %-*s %10.2f %10.2f %10.2f %10.2f"
          % (w, "合计（元/月）", c["处理"], c["存储"], c["分发"], c["合计"]))
    print("")
    print("  四栏口径（报价单必须这样分，理由见 docs/stage6-graduation.md §3）：")
    print("    处理（生产侧）  %.2f 元/月  ← 开播前算得死，可承诺" % c["处理"])
    print("    存储           %.2f 元/月  ← 随保留策略线性增长，可承诺" % c["存储"])
    print("    分发（分发侧）  %.2f 元/月  ← 随观众数膨胀，不可承诺，要留风险条款" % c["分发"])
    print("    一次性          0.00 元/月  ← 开通免费；存量迁移、联调、培训另计")
    print(line)
    print("  分发占比 %.1f%% —— 这个数字决定你在客户面前先谈什么" %
          (c["分发"] / c["合计"] * 100 if c["合计"] else 0))
    print("")


def render_opt(c, p, s):
    """三条优化杠杆。前两条真省钱，第三条算出来是负收益，用来反证。"""
    print("═" * 66)
    print("  优化杠杆测算（不改业务，只改配置）")
    print("═" * 66)

    sv = c["_sv"]
    live = c["_live"]

    # 杠杆 1：UGC 播放默认档 2.0 Mbps → 1.2 Mbps（1080p 优降到 720p 优先）
    base_br = s["short_video"]["play_bitrate"]
    new_br = 1.2
    play_gb = sv["月播放流量(GB)"]
    save1 = play_gb * (1 - new_br / float(base_br)) * p["css_traffic"]
    print("  [1] 短视频播放默认档 %.1f → %.1f Mbps（首屏按 720P 起播）"
          % (base_br, new_br))
    print("      省流量 %.1f GB/月 → 省 %.2f 元/月（%.1f%% 的 UGC 分发费）"
          % (play_gb * (1 - new_br / float(base_br)), save1, save1 / sv["流量费(元)"] * 100))
    print("      代价：大屏/投屏用户看到 720P。做法是「自适应码流 + 默认选中 720P」，不是硬编码低清。")
    print("")

    # 杠杆 2：直播码率 2.0 → 1.5 Mbps（同屏同清晰度下靠编码效率换，不是降清晰度档）
    live_br = s["live_commerce"]["bitrate"]
    new_live = 1.5
    live_delivery = live["合计(元/月)"] - live["转码费(元)"]
    save2 = live_delivery * (1 - new_live / float(live_br))
    print("  [2] 直播码率 %.1f → %.1f Mbps（换极速高清编码，清晰度档位不变）"
          % (live_br, new_live))
    print("      省分发 %.2f 元/月" % save2)
    print("      代价：清晰度档位不变，靠编码效率换；但剧烈运动画面必须复测（阶段五见过局部掉分）。")
    print("")

    # 杠杆 3：UGC 全量开极速高清 —— 反证题，算出来是净亏
    minutes = sv["月转码时长(min)"]
    normal_price = sum(s["short_video"]["ladder_prices"])
    tsc_price = p["mps_tsc_480"] + p["mps_tsc_720"] + p["mps_tsc_1080"]
    tr_cost = minutes * (tsc_price - normal_price)
    # 实测：极速高清体积只有普通转码的 41.4%（阶段五 §7 真机）
    save3 = sv["流量费(元)"] * 0.586
    print("  [3] 短视频 UGC 全量开极速高清（反证：这条不该做）")
    print("      转码费 +%.2f 元/月（%.4f → %.4f 元/分钟 × %d 分钟）"
          % (tr_cost, normal_price, tsc_price, int(minutes)))
    print("      分发省 %.2f 元/月（按阶段五实测体积 −58.6%% 折算）" % save3)
    print("      净效果 %+.2f 元/月 → %s"
          % (save3 - tr_cost, "亏，不要全量开" if save3 < tr_cost else "赚"))
    print("      ★ 这就是「回本线」在真实业务里的样子：UGC 每条视频播不满 76 次，转码差价收不回来。")
    print("")

    total_save = save1 + save2
    print("  %s" % ("─" * 62))
    print("  杠杆 1+2 合计可省 %.2f 元/月，占原报价 %.1f%%" % (total_save, total_save / c["合计"] * 100))
    print("  这两条都不降清晰度档位，属于「同质量少花钱」，可以直接写进方案。")
    print("")


def main():
    profile = avcalc.load_yaml(avcalc.PROFILE)
    p, s = profile["pricing"], profile["scenarios"]
    ctx = build(p, s)

    if "--json" in sys.argv:
        out = {k: v for k, v in ctx.items() if not k.startswith("_")}
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return

    render(ctx)
    if "--opt" in sys.argv:
        render_opt(ctx, p, s)

    print("  数据基线：av-profile.yaml（刊例价，随官网调整，正式报价须核对当日价）")
    print("  单位换算：本单用 1024 进制；腾讯云账单流量用 1000（1TB = 1000GB）")
    print("")


if __name__ == "__main__":
    main()
