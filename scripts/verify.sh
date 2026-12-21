#!/usr/bin/env bash
# ============================================================
# av-ops-lab 自动校验脚本
#
# 用法：
#   bash scripts/verify.sh stage1
#   bash scripts/verify.sh stage2
#   bash scripts/verify.sh stage3
#   bash scripts/verify.sh stage4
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
  all)
    stage1
    stage2
    stage3
    stage4
    ;;
  *)
    printf '未知参数: %s\n用法: bash scripts/verify.sh [stage1|stage2|stage3|stage4|all]\n' "${TARGET}"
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
