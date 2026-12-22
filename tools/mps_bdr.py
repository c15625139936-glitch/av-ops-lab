#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
BD-rate 计算器（零依赖，纯标准库）

为什么需要它：
  "极速高清比普通转码省 30% 码率" 这句话是厂商给的，不能直接抄进报价。
  真正的比较方式是：在**相同画质**下比码率，或在**相同码率**下比画质。
  BD-rate（Bjontegaard Delta Rate）就是前者的标准答案：
  把两条 RD 曲线（码率-质量）拟合成曲线，在重叠画质区间上积分求平均码率差，
  输出一个百分数——"B 方案在同等画质下比 A 方案省了多少码率"。

用法：
  python3 tools/mps_bdr.py \\
    --a "1200:93.1, 1800:95.0, 2600:96.2, 3600:97.0" \\
    --b "900:93.2, 1400:95.1, 2000:96.3, 2800:97.0"

  每点写成 "码率kbps:质量"，质量可以是 VMAF / PSNR / SSIM（只要两组用同一指标）。
  --a 为基准方案（普通转码），--b 为对比方案（极速高清）。

输出：
  BD-rate 为负数 = B 比 A 省码率；-30% 即同等画质下 B 少用 30% 码率。
"""

import sys
import math
import argparse


def gauss_solve(A, b):
    """高斯消元解线性方程组 A x = b（A 为方阵，纯 Python 实现）。"""
    n = len(A)
    M = [row[:] + [b[i]] for i, row in enumerate(A)]
    for col in range(n):
        piv = max(range(col, n), key=lambda r: abs(M[r][col]))
        if abs(M[piv][col]) < 1e-12:
            raise ValueError("矩阵奇异，无法拟合（检查是否所有质量点相同）")
        M[col], M[piv] = M[piv], M[col]
        pv = M[col][col]
        for j in range(col, n + 1):
            M[col][j] /= pv
        for r in range(n):
            if r == col:
                continue
            f = M[r][col]
            if f == 0:
                continue
            for j in range(col, n + 1):
                M[r][j] -= f * M[col][j]
    return [M[i][n] for i in range(n)]


def polyfit(xs, ys, deg):
    """最小二乘多项式拟合，返回系数 [c0, c1, ..., cdeg]（c0 为常数项）。"""
    deg = min(deg, len(xs) - 1)
    m = deg + 1
    # 正规方程 (X^T X) c = X^T y
    A = [[0.0] * m for _ in range(m)]
    b = [0.0] * m
    for i in range(m):
        for j in range(m):
            A[i][j] = sum(x ** (i + j) for x in xs)
        b[i] = sum((x ** i) * y for x, y in zip(xs, ys))
    return gauss_solve(A, b)


def polyval(c, x):
    return sum(ci * (x ** i) for i, ci in enumerate(c))


def integrate(c, lo, hi, n=2000):
    """对多项式在 [lo, hi] 上做复合辛普森积分。"""
    if n % 2:
        n += 1
    h = (hi - lo) / n
    s = polyval(c, lo) + polyval(c, hi)
    for k in range(1, n):
        s += (4 if k % 2 else 2) * polyval(c, lo + k * h)
    return s * h / 3.0


def parse_points(text):
    pts = []
    # 逗号、分号、全角分号都可作点与点之间的分隔符（小数点用的是 "."，不冲突）
    for chunk in text.replace("；", ";").replace("，", ",").replace(",", ";").split(";"):
        chunk = chunk.strip()
        if not chunk:
            continue
        if ":" not in chunk:
            raise ValueError('点格式错误，应为 "码率:质量"，收到：' + chunk)
        r, q = chunk.split(":", 1)
        rate = float(r.strip())
        qual = float(q.strip())
        if rate <= 0:
            raise ValueError("码率必须大于 0：" + chunk)
        pts.append((rate, qual))
    if len(pts) < 3:
        raise ValueError("至少需要 3 个点（建议 4 个，三次拟合需要 4 点）")
    return pts


def bd_rate(base, test, deg=3):
    """返回 (BD-rate 百分数, 重叠质量区间, 两曲线平均 log 码率差)。"""
    rb = [p[0] for p in base]
    qb = [p[1] for p in base]
    rt = [p[0] for p in test]
    qt = [p[1] for p in test]

    # 自变量用质量，因变量用 log10(码率)：这样积分出来的差值可以直接还原成百分比
    cb = polyfit(qb, [math.log10(r) for r in rb], deg)
    ct = polyfit(qt, [math.log10(r) for r in rt], deg)

    lo = max(min(qb), min(qt))
    hi = min(max(qb), max(qt))
    if hi <= lo:
        raise ValueError("两条曲线的质量区间没有重叠，无法比较")

    diff = [ct[i] - cb[i] for i in range(len(ct))]
    avg = integrate(diff, lo, hi) / (hi - lo)
    return (10 ** avg - 1.0) * 100.0, (lo, hi), avg


def main():
    ap = argparse.ArgumentParser(description="BD-rate 计算器（同等画质比码率）")
    ap.add_argument("--a", required=True, help='基准方案点集，如 "1200:93.1,1800:95.0,2600:96.2,3600:97.0"')
    ap.add_argument("--b", required=True, help='对比方案点集，如 "900:93.2,1400:95.1,2000:96.3,2800:97.0"')
    ap.add_argument("--deg", type=int, default=3, help="拟合阶数，默认 3")
    args = ap.parse_args()

    try:
        base = parse_points(args.a)
        test = parse_points(args.b)
        pct, (lo, hi), avg = bd_rate(base, test, args.deg)
    except ValueError as e:
        print("错误：" + str(e))
        return 1

    print("")
    print("基准方案 A（普通转码）")
    for r, q in base:
        print("   %8.0f kbps  质量 %6.2f" % (r, q))
    print("对比方案 B（极速高清）")
    for r, q in test:
        print("   %8.0f kbps  质量 %6.2f" % (r, q))

    print("")
    print("重叠质量区间：%0.2f ～ %0.2f" % (lo, hi))
    print("平均 log10 码率差：%+.4f" % avg)
    print("")
    if pct < 0:
        print("BD-rate：%+.1f%%   → B 在同等画质下比 A 省 %.1f%% 码率" % (pct, -pct))
    elif pct > 0:
        print("BD-rate：%+.1f%%   → B 在同等画质下比 A 多用 %.1f%% 码率" % (pct, pct))
    else:
        print("BD-rate：0.0%   → 两者码率效率相同")

    # 换算成钱：这是本工具真正的用途
    print("")
    print("换算成钱（按 0.26 元/GB 播放流量）：")
    for r, q in base:
        new_r = r * (1 + pct / 100.0)
        save_mb = (r - new_r) / 8.0 * 60.0 / 1000.0  # 每分钟省下的 MB
        print("   源 %5.0f kbps 档：同等画质 B 为 %6.0f kbps，每分钟省 %5.2f MB，每万次播放省 %6.1f 元"
              % (r, new_r, save_mb, save_mb * 10000 / 1000.0 * 0.26))
    print("")
    return 0


if __name__ == "__main__":
    sys.exit(main())
