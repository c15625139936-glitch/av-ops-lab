#!/usr/bin/env bash
# ============================================================
# av-ops-lab 自动校验脚本
#
# 用法：
#   bash scripts/verify.sh stage1
#   bash scripts/verify.sh stage2
#   bash scripts/verify.sh stage3
#   bash scripts/verify.sh stage4
#   bash scripts/verify.sh stage5
#   bash scripts/verify.sh stage6
#   bash scripts/verify.sh all
#
# 兼容性：必须能在 macOS 自带 bash 3.2.57 下运行。
#   规则一：变量后紧跟中文或全角符号时，一律写 ${var}
#   规则二：禁用 bash 4+ 语法（关联数组 / mapfile / ${var,,} / &>> / wait -n）
# ============================================================

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "${ROOT}" || exit 1

PASS=0
FAIL=0

ok()    { printf '  \033[32m✓\033[0m %s\n' "$1"; PASS=$((PASS + 1)); }
bad()   { printf '  \033[31m✗\033[0m %s\n' "$1"; FAIL=$((FAIL + 1)); }
info()  { printf '  \033[36m·\033[0m %s\n' "$1"; }
title() { printf '\n\033[1m【%s】%s\033[0m\n' "$1" "$2"; }

need_file() {
  if [ -f "$1" ]; then
    ok "存在 ${1}"
  else
    bad "缺失 ${1}"
  fi
}

# near 描述 实际值 期望值 容差
near() {
  local desc="$1" a="$2" e="$3" t="$4"
  if awk -v a="${a}" -v e="${e}" -v t="${t}" 'BEGIN { d = a - e; if (d < 0) d = -d; exit !(d <= t) }'; then
    ok "${desc}（${a} ≈ ${e}）"
  else
    bad "${desc}（实际 ${a}，期望 ${e}）"
  fi
}

# pyval <表达式>  —— 用 python3 求值，失败输出空
pyval() {
  python3 -c "print(${1})" 2>/dev/null
}

# ============================================================
# 阶段一
# ============================================================
stage1() {
  printf '\n══════════════════════════════════════════════════════\n'
  printf '\033[1m  阶段一：音视频概述与参数沙盘\033[0m\n'
  printf '══════════════════════════════════════════════════════\n'

  title 1 "交付物"
  need_file "av-profile.yaml"
  need_file "tools/avcalc.py"
  need_file "docs/stage1-basics.md"
  need_file "docs/billing-models.md"
  need_file "docs/cost-guardrails.md"
  need_file "acceptance/README.md"
  need_file "acceptance/stage1-验收.md"
  need_file "acceptance/stage1-答案.md"
  need_file "acceptance/错题本.md"
  need_file "README.md"

  title 2 "测算器可执行"
  if python3 tools/avcalc.py >/dev/null 2>&1; then
    ok "python3 tools/avcalc.py 正常退出"
  else
    bad "python3 tools/avcalc.py 执行失败"
  fi

  if python3 tools/avcalc.py 2>/dev/null | grep -q "短视频 UGC"; then
    ok "输出含「短视频 UGC」场景"
  else
    bad "输出缺少「短视频 UGC」场景"
  fi

  if python3 tools/avcalc.py 2>/dev/null | grep -q "企业视频会议"; then
    ok "输出含「企业视频会议」场景"
  else
    bad "输出缺少「企业视频会议」场景"
  fi

  title 3 "参数自洽性"
  local n_ladder n_price
  n_ladder=$(python3 - <<'PY' 2>/dev/null
import sys
sys.path.insert(0, 'tools')
import avcalc
p = avcalc.load_yaml('av-profile.yaml')
print(len(p['scenarios']['short_video']['ladders']))
PY
)
  n_price=$(python3 - <<'PY' 2>/dev/null
import sys
sys.path.insert(0, 'tools')
import avcalc
p = avcalc.load_yaml('av-profile.yaml')
print(len(p['scenarios']['short_video']['ladder_prices']))
PY
)
  info "转码档位数 ${n_ladder} / 单价数 ${n_price}"
  if [ -n "${n_ladder}" ] && [ "${n_ladder}" = "${n_price}" ]; then
    ok "码率档位与单价数量一致"
  else
    bad "码率档位与单价数量不一致"
  fi

  title 4 "公式自检"
  local v
  v=$(pyval "4 * 3600 / 8 / 1024")
  near "4Mbps 1小时体积(GB)" "${v}" "1.76" "0.02"

  v=$(pyval "10000 / 9")
  near "TRTC FHD 免费额度可撑分钟" "${v}" "1111.11" "1.0"

  v=$(pyval "8000 * 2")
  near "8000并发x2Mbps 带宽(Mbps)" "${v}" "16000" "1"

  v=$(pyval "10000 * (0.016 + 0.032 + 0.061)")
  near "三档转码1万分钟费用(元)" "${v}" "1090" "0.5"

  v=$(pyval "10000 * (0.016 + 0.032)")
  near "两档转码1万分钟费用(元)" "${v}" "480" "0.5"

  v=$(pyval "2000 * 0.63 * 30")
  near "2000Mbps日峰值带宽费30天(元)" "${v}" "37800" "1"

  v=$(pyval "0.65 / (0.26 / 8000) / 3600")
  near "带宽流量临界点(小时,1000进制)" "${v}" "5.56" "0.02"

  title 5 "计费模型输出"
  if python3 tools/avcalc.py live_commerce 2>/dev/null | grep -q "推荐计费方式"; then
    ok "输出含「推荐计费方式」"
  else
    bad "输出缺「推荐计费方式」"
  fi

  if python3 tools/avcalc.py live_commerce --base=1000 2>/dev/null | grep -q "108000"; then
    ok "1000 进制下月流量为 108000GB"
  else
    bad "1000 进制下月流量应等于 108000GB"
  fi

  title 6 "文档内容抽查"
  if grep -q '```mermaid' "docs/stage1-basics.md" 2>/dev/null; then
    ok "stage1 手册含 mermaid 图"
  else
    bad "stage1 手册缺 mermaid 图"
  fi

  local kw
  for kw in "码率" "GOP" "WebRTC" "短边" "人·分钟"; do
    if grep -q "${kw}" "docs/stage1-basics.md" 2>/dev/null; then
      ok "手册覆盖关键词「${kw}」"
    else
      bad "手册缺关键词「${kw}」"
    fi
  done

  title 7 "验收单结构"
  local grp
  for grp in "A 组" "B 组" "C 组"; do
    if grep -q "${grp}" "acceptance/stage1-验收.md" 2>/dev/null; then
      ok "验收单含「${grp}」"
    else
      bad "验收单缺「${grp}」"
    fi
  done

  if grep -q "自评表" "acceptance/stage1-验收.md" 2>/dev/null; then
    ok "验收单含自评表"
  else
    bad "验收单缺自评表"
  fi
}

# ============================================================
# 阶段二
# ============================================================
stage2() {
  printf '\n══════════════════════════════════════════════════════\n'
  printf '\033[1m  阶段二：云点播 VOD 全链路\033[0m\n'
  printf '══════════════════════════════════════════════════════\n'

  title 1 "交付物"
  need_file "docs/stage2-vod.md"
  need_file "acceptance/stage2-验收.md"
  need_file "acceptance/stage2-答案.md"

  title 2 "手册内容抽查"
  local kw
  for kw in "转码模板" "截图" "水印" "审核" "防盗链" "降冷" "SubAppId"; do
    if grep -q "${kw}" "docs/stage2-vod.md" 2>/dev/null; then
      ok "手册覆盖关键词「${kw}」"
    else
      bad "手册缺关键词「${kw}」"
    fi
  done

  title 3 "公式自检"
  local v
  v=$(pyval "1 * (0.016 + 0.032)")
  near "60秒两档转码费(元)" "${v}" "0.048" "0.001"

  v=$(pyval "2000 * 60 / 8 / 1000")
  near "720p 60秒输出体积(MB)" "${v}" "15" "0.1"

  v=$(pyval "50 * 15 / 1000 * 0.099")
  near "50个720p存一月(元)" "${v}" "0.0743" "0.001"

  v=$(pyval "1000 * 30 * 2000 / 8 / 1000 / 1000")
  near "1000次30秒播放流量(GB)" "${v}" "7.5" "0.01"

  v=$(pyval "1000 * 30 * 2000 / 8 / 1000 / 1000 * 0.26")
  near "1000次30秒播放流量费(元)" "${v}" "1.95" "0.01"

  v=$(pyval "1 * (0.016 + 0.032 + 0.061)")
  near "60秒三档转码费(元)" "${v}" "0.109" "0.001"

  v=$(pyval "1000000 * 30 * 2000 / 8 / 1000 / 1000")
  near "百万播放日流量(GB)" "${v}" "7500" "1"

  v=$(pyval "1000000 * 30 * 2000 / 8 / 1000 / 1000 * 0.25")
  near "百万播放日流量费(元,2-10TB档)" "${v}" "1875" "1"

  title 4 "验收单结构"
  local grp
  for grp in "A 组" "B 组" "C 组"; do
    if grep -q "${grp}" "acceptance/stage2-验收.md" 2>/dev/null; then
      ok "验收单含「${grp}」"
    else
      bad "验收单缺「${grp}」"
    fi
  done
}

# ============================================================
# 阶段三
# ============================================================
stage3() {
  printf '\n══════════════════════════════════════════════════════\n'
  printf '\033[1m  阶段三：实时音视频 TRTC 全链路\033[0m\n'
  printf '══════════════════════════════════════════════════════\n'

  title 1 "交付物"
  need_file "docs/stage3-trtc.md"
  need_file "acceptance/stage3-验收.md"
  need_file "acceptance/stage3-答案.md"
  need_file "tools/trtc-room.html"
  need_file "tools/gen_usersig.py"

  title 2 "手册内容抽查"
  local kw
  for kw in "总分辨率" "userSig" "抵扣系数" "云端录制" "混流" "旁路" "300"; do
    if grep -q "${kw}" "docs/stage3-trtc.md" 2>/dev/null; then
      ok "手册覆盖关键词「${kw}」"
    else
      bad "手册缺关键词「${kw}」"
    fi
  done

  title 3 "公式自检"
  local v3

  v3=$(pyval "2 * 0.028")
  near "1v1 720p 每分钟费用(元)" "${v3}" "0.056" "0.0001"

  v3=$(pyval "10000 / (2 * 4)")
  near "免费包可通话分钟(1v1 720p)" "${v3}" "1250" "1"

  v3=$(pyval "10000 / (2 * 9)")
  near "免费包可通话分钟(1v1 1080p)" "${v3}" "555.6" "0.2"

  v3=$(pyval "3 * 0.063")
  near "3人720p 每分钟费用(元)" "${v3}" "0.189" "0.0001"

  v3=$(pyval "2 * 921600")
  near "3人会议每人总分辨率" "${v3}" "1843200" "1"

  v3=$(pyval "0.189 / 0.056")
  near "3人 vs 1v1 倍数" "${v3}" "3.375" "0.001"

  v3=$(pyval "4 * 0.112 * 60")
  near "4人720p 60分钟费用(元)" "${v3}" "26.88" "0.01"

  v3=$(pyval "2 * 0.014")
  near "1v1 标清每分钟费用(元)" "${v3}" "0.028" "0.0001"

  title 4 "验收单结构"
  local grp3
  for grp3 in "A 组" "B 组" "C 组"; do
    if grep -q "${grp3}" "acceptance/stage3-验收.md" 2>/dev/null; then
      ok "验收单含「${grp3}」"
    else
      bad "验收单缺「${grp3}」"
    fi
  done
}

# ============================================================
# 阶段四
# ============================================================
stage4() {
  printf '\n══════════════════════════════════════════════════════\n'
  printf '\033[1m  阶段四：云直播 CSS 全链路\033[0m\n'
  printf '══════════════════════════════════════════════════════\n'

  title 1 "交付物"
  need_file "docs/stage4-live.md"
  need_file "acceptance/stage4-验收.md"
  need_file "acceptance/stage4-答案.md"
  need_file "tools/gen_live_url.py"
  need_file "tools/live-play.html"

  title 2 "手册内容抽查"
  local kw4
  for kw4 in "推流域名" "CNAME" "txSecret" "txTime" "GOP" "快直播" "音频转码"; do
    if grep -q "${kw4}" "docs/stage4-live.md" 2>/dev/null; then
      ok "手册覆盖关键词「${kw4}」"
    else
      bad "手册缺关键词「${kw4}」"
    fi
  done

  title 3 "公式自检"
  local v4

  v4=$(pyval "20 * 8 * 1000 / 1 / 3600")
  near "20GB 免费额度@1Mbps 可播小时" "${v4}" "44.4" "0.1"

  v4=$(pyval "20 * 8 * 1000 / 2 / 3600")
  near "20GB 免费额度@2Mbps 可播小时" "${v4}" "22.2" "0.1"

  v4=$(pyval "1628 / 8 * 300 / 1000")
  near "5分钟 1628kbps 单观众流量(MB)" "${v4}" "61.05" "0.1"

  v4=$(pyval "1628 / 8 * 300 / 1000 / 1000 * 0.26")
  near "该流量费用(元)" "${v4}" "0.0159" "0.001"

  v4=$(pyval "1628 / 8 * 1800 / 1000")
  near "1000观众30分钟流量(GB)" "${v4}" "366.3" "0.5"

  v4=$(pyval "0.016 * 5")
  near "480P 转码5分钟(元)" "${v4}" "0.08" "0.001"

  v4=$(pyval "0.016 * 120 + 0.0325 * 120")
  near "480P+720P 转码2小时(元)" "${v4}" "5.82" "0.01"

  v4=$(pyval "1025.64 / (1628 / 8 * 3600 / 1000 * 0.25)")
  near "流量带宽临界点(小时)" "${v4}" "5.6" "0.1"

  title 4 "验收单结构"
  local grp4
  for grp4 in "A 组" "B 组" "C 组"; do
    if grep -q "${grp4}" "acceptance/stage4-验收.md" 2>/dev/null; then
      ok "验收单含「${grp4}」"
    else
      bad "验收单缺「${grp4}」"
    fi
  done
}

# ============================================================
# 阶段五
# ============================================================
stage5() {
  printf '\n══════════════════════════════════════════════════════\n'
  printf '\033[1m  阶段五：视频处理 MPS + 云创多媒体\033[0m\n'
  printf '══════════════════════════════════════════════════════\n'

  title 1 "交付物"
  need_file "docs/stage5-media.md"
  need_file "acceptance/stage5-验收.md"
  need_file "acceptance/stage5-答案.md"
  need_file "tools/mps_bdr.py"

  title 2 "手册内容抽查"
  local kw5
  for kw5 in "极速高清" "BD-rate" "播单型" "通用型" "资源包" "视频增强" "PGM"; do
    if grep -q "${kw5}" "docs/stage5-media.md" 2>/dev/null; then
      ok "手册覆盖关键词「${kw5}」"
    else
      bad "手册缺关键词「${kw5}」"
    fi
  done

  title 3 "公式自检"
  local v5

  v5=$(pyval "0.099 - 0.0325")
  near "720P 极速高清与普通转码差价(元)" "${v5}" "0.0665" "0.0001"

  v5=$(pyval "450 / 8 * 60 / 1000")
  near "450kbps 差值 60 秒省下流量(MB)" "${v5}" "3.375" "0.01"

  v5=$(pyval "450 / 8 * 60 / 1000 / 1000 * 0.26")
  near "单次播放省下的钱(元)" "${v5}" "0.0008775" "0.00001"

  v5=$(pyval "0.0665 / (450 / 8 * 60 / 1000 / 1000 * 0.26)")
  near "极速高清回本次数(次)" "${v5}" "76" "1"

  v5=$(pyval "0.2 + 0.063")
  near "1080P 增强+转码总费用(元)" "${v5}" "0.263" "0.001"

  v5=$(pyval "0.331 * 120 * 30")
  near "导播台720P通用型 120分钟/天 月费(元)" "${v5}" "1191.6" "0.5"

  v5=$(pyval "1450 - 0.331 * 120 * 30")
  near "买30天包比按量多花的钱(元)" "${v5}" "258.4" "0.5"

  v5=$(pyval "1450 / 0.331 / 60 / 30")
  near "30天包回本线(小时/天)" "${v5}" "2.44" "0.02"

  v5=$(pyval "0.1 * 3.25 * 60")
  near "虚拟背景60分钟费用(元)" "${v5}" "19.5" "0.1"

  v5=$(pyval "90 * 15")
  near "转推第三方15Mbps月费(元)" "${v5}" "1350" "1"

  title 4 "BD-rate 工具自检"
  local r5

  r5=$(python3 tools/mps_bdr.py --a "1200:93.1,1800:95.0,2600:96.2,3600:97.0" \
        --b "1200:93.1,1800:95.0,2600:96.2,3600:97.0" 2>/dev/null | grep -c "BD-rate：0.0%")
  if [ "${r5}" = "1" ]; then
    ok "相同曲线 → BD-rate 0.0%"
  else
    bad "相同曲线未输出 0.0%（实际 ${r5}）"
  fi

  r5=$(python3 tools/mps_bdr.py --a "1200:93.1,1800:95.0,2600:96.2,3600:97.0" \
        --b "840:93.1,1260:95.0,1820:96.2,2520:97.0" 2>/dev/null | grep -c "BD-rate：-30.0%")
  if [ "${r5}" = "1" ]; then
    ok "码率 ×0.7 → BD-rate -30.0%"
  else
    bad "码率 ×0.7 未输出 -30.0%（实际 ${r5}）"
  fi

  title 5 "验收单结构"
  local grp5
  for grp5 in "A 组" "B 组" "C 组"; do
    if grep -q "${grp5}" "acceptance/stage5-验收.md" 2>/dev/null; then
      ok "验收单含「${grp5}」"
    else
      bad "验收单缺「${grp5}」"
    fi
  done
}


# ============================================================
# 阶段六：毕业方案（综合报价单 + 全模块模拟考）
# ============================================================
stage6() {
  printf '\n══════════════════════════════════════════════════════\n'
  printf '\033[1m  阶段六：毕业方案（综合报价单 + 模拟考）\033[0m\n'
  printf '══════════════════════════════════════════════════════\n'

  title 1 "交付物"
  need_file "docs/stage6-graduation.md"
  need_file "acceptance/stage6-验收.md"
  need_file "acceptance/stage6-验收-已填.md"
  need_file "acceptance/stage6-答案.md"
  need_file "tools/quote.py"

  title 2 "手册内容抽查"
  local kw6
  for kw6 in "四栏" "分发占比" "回本线" "BD-rate" "风险条款" "模拟考" "50.8"; do
    if grep -q "${kw6}" "docs/stage6-graduation.md" 2>/dev/null; then
      ok "手册覆盖关键词「${kw6}」"
    else
      bad "手册缺关键词「${kw6}」"
    fi
  done

  title 3 "报价单自检（tools/quote.py）"
  local q6 total6 proc6 stor6 deliv6 share6
  q6=$(python3 tools/quote.py 2>/dev/null)
  if [ -n "${q6}" ]; then
    ok "python3 tools/quote.py 正常退出"
  else
    bad "python3 tools/quote.py 无法运行"
  fi

  total6=$(printf '%s\n' "${q6}" | grep '合计（元/月）' | awk '{print $NF}')
  near "报价单合计(元/月)" "${total6:-0}" "56771.94" "0.02"

  proc6=$(printf '%s\n' "${q6}" | grep '合计（元/月）' | awk '{print $(NF-3)}')
  near "处理（生产侧）合计(元/月)" "${proc6:-0}" "27626.00" "0.02"

  stor6=$(printf '%s\n' "${q6}" | grep '合计（元/月）' | awk '{print $(NF-2)}')
  near "存储合计(元/月)" "${stor6:-0}" "295.84" "0.02"

  deliv6=$(printf '%s\n' "${q6}" | grep '合计（元/月）' | awk '{print $(NF-1)}')
  near "分发合计(元/月)" "${deliv6:-0}" "28850.10" "0.02"

  share6=$(printf '%s\n' "${q6}" | grep '分发占比' | awk '{print $2}' | tr -d '%')
  near "分发占比(%)" "${share6:-0}" "50.8" "0.1"

  # 与 avcalc 四场景合计必须完全一致（两套算法不能对不上）
  local ac6
  ac6=$(python3 tools/avcalc.py 2>/dev/null | grep '四个场景合计' | awk '{print $NF}')
  near "与 avcalc 合计一致性校验" "${ac6:-0}" "${total6:-0}" "0.001"

  title 4 "优化杠杆自检（--opt）"
  local o6
  o6=$(python3 tools/quote.py --opt 2>/dev/null)
  if printf '%s' "${o6}" | grep -q '省 571.29 元/月'; then
    ok "杠杆 1（播放档降到 1.2Mbps）省 571.29"
  else
    bad "杠杆 1 未输出 571.29"
  fi
  if printf '%s' "${o6}" | grep -q '省分发 6855.47 元/月'; then
    ok "杠杆 2（直播码率降到 1.5Mbps）省 6855.47"
  else
    bad "杠杆 2 未输出 6855.47"
  fi
  if printf '%s' "${o6}" | grep -q '净效果 -1673.06 元/月'; then
    ok "杠杆 3（UGC 全量极速高清）净亏 1673.06"
  else
    bad "杠杆 3 未输出 -1673.06"
  fi
  if printf '%s' "${o6}" | grep -q '合计可省 7426.76 元/月'; then
    ok "杠杆 1+2 合计省 7426.76"
  else
    bad "杠杆 1+2 合计未输出 7426.76"
  fi

  title 5 "公式自检"
  local v6

  v6=$(pyval "28850.10 / 56771.94 * 100")
  near "分发占比(%)" "${v6}" "50.815" "0.01"

  v6=$(pyval "2000 * 0.63 * 30")
  near "直播按带宽月费(元)" "${v6}" "37800" "0.5"

  v6=$(pyval "120 * 3600 * 2000 / 8 / 1024 * 0.26")
  near "直播按流量月费(元)" "${v6}" "27421.875" "1"

  v6=$(pyval "0.65 / (1 / 8 / 1024 * 0.26) / 3600")
  near "流量/带宽临界点(小时/天，1Mbps 落 0.65 档)" "${v6}" "5.69" "0.02"

  v6=$(pyval "10000 * (0.36 - 0.109)")
  near "UGC 全量极速高清转码增量(元)" "${v6}" "2510" "0.5"

  v6=$(pyval "56771.94 * 12")
  near "方案年化(元)" "${v6}" "681263.28" "0.5"

  title 6 "验收单与答案结构"
  local grp6
  for grp6 in "A 组" "B 组" "C 组" "模拟考"; do
    if grep -q "${grp6}" "acceptance/stage6-验收.md" 2>/dev/null; then
      ok "验收单含「${grp6}」"
    else
      bad "验收单缺「${grp6}」"
    fi
  done

  if grep -q "口试" "acceptance/stage6-答案.md" 2>/dev/null; then
    ok "答案版含口试评分"
  else
    bad "答案版缺口试评分"
  fi
}

# ============================================================
# 主流程
# ============================================================
TARGET="${1:-stage1}"

case "${TARGET}" in
  stage1)
    stage1
    ;;
  stage2)
    stage2
    ;;
  stage3)
    stage3
    ;;
  stage4)
    stage4
    ;;
  stage5)
    stage5
    ;;
  stage6)
    stage6
    ;;
  all)
    stage1
    stage2
    stage3
    stage4
    stage5
    stage6
    ;;
  *)
    printf '未知参数: %s\n用法: bash scripts/verify.sh [stage1|stage2|stage3|stage4|stage5|stage6|all]\n' "${TARGET}"
    exit 1
    ;;
esac

printf '\n──────────────────────────────────────────────────────\n'
if [ "${FAIL}" -eq 0 ]; then
  printf '  \033[32m通过：%s 项全绿，阶段校验完成\033[0m\n' "${PASS}"
  printf '──────────────────────────────────────────────────────\n\n'
  exit 0
else
  printf '  \033[31m未通过：%s 项通过，%s 项失败\033[0m\n' "${PASS}" "${FAIL}"
  printf '──────────────────────────────────────────────────────\n\n'
  exit 1
fi
