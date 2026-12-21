#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 TRTC UserSig（TLS-Sig-API v2），零依赖，只用标准库。

算法与腾讯云官方 tls-sig-api-v2-python 完全一致：
    content  = "TLS.identifier:<userid>\\n" + "TLS.sdkappid:<sdkappid>\\n"
             + "TLS.time:<now>\\n" + "TLS.expire:<expire>\\n"
    sig      = base64( HMAC-SHA256(key, content) )            ← 标准 base64
    doc      = {"TLS.ver":"2.0", "TLS.identifier":…, "TLS.sdkappid":…,
                "TLS.expire":…, "TLS.time":…, "TLS.sig": sig}
    usersig  = base64_url( zlib.compress( json.dumps(doc) ) )
    base64_url: '+'→'*'   '/'→'-'   '='→'_'

用法：
    python3 tools/gen_usersig.py --sdkappid 1400000000 --key <SDK密钥> --users zhuanz_a,zhuanz_b

    # 密钥也可以用环境变量，避免写进 shell history
    export TRTC_KEY=xxxx
    python3 tools/gen_usersig.py --sdkappid 1400000000 --users zhuanz_a,zhuanz_b

⚠️ 安全：UserSig 只能在本地/服务端生成。真实业务里绝不能把 SDK 密钥下发到客户端，
   否则任何人拿到密钥就能伪造任意用户的签名。本脚本仅用于本地实验。
"""

import argparse
import base64
import hashlib
import hmac
import json
import os
import sys
import time
import zlib


def b64_url(raw: bytes) -> str:
    s = base64.b64encode(raw).decode("utf-8")
    return s.replace("+", "*").replace("/", "-").replace("=", "_")


def gen_usersig(sdkappid: int, key: str, userid: str, expire: int = 86400) -> str:
    now = int(time.time())
    content = (
        "TLS.identifier:" + str(userid) + "\n"
        + "TLS.sdkappid:" + str(int(sdkappid)) + "\n"
        + "TLS.time:" + str(now) + "\n"
        + "TLS.expire:" + str(int(expire)) + "\n"
    )
    sig = base64.b64encode(
        hmac.new(key.encode("utf-8"), content.encode("utf-8"), hashlib.sha256).digest()
    ).decode("utf-8")

    doc = {
        "TLS.ver": "2.0",
        "TLS.identifier": str(userid),
        "TLS.sdkappid": int(sdkappid),
        "TLS.expire": int(expire),
        "TLS.time": now,
        "TLS.sig": sig,
    }
    raw = json.dumps(doc).encode("utf-8")
    return b64_url(zlib.compress(raw))


def main() -> int:
    ap = argparse.ArgumentParser(description="生成 TRTC UserSig（TLS-Sig-API v2）")
    ap.add_argument("--sdkappid", required=True, type=int,
                    help="TRTC 应用管理里的 SDKAppID（十位数字，如 1400123456）")
    ap.add_argument("--key", default=os.environ.get("TRTC_KEY", ""), help="SDK 密钥；不填则读环境变量 TRTC_KEY")
    ap.add_argument("--users", required=True, help="用户 ID，逗号分隔，如 zhuanz_a,zhuanz_b")
    ap.add_argument("--expire", type=int, default=86400, help="有效期秒数，默认 86400（1 天）")
    args = ap.parse_args()

    if not args.key:
        print("缺少密钥：请用 --key 传入，或先 export TRTC_KEY=xxxx", file=sys.stderr)
        return 1

    # 防呆一：占位符没替换
    if any(ord(ch) > 127 for ch in args.key) or args.key.strip() in ("", "你的SDK密钥", "xxxx"):
        print("密钥看起来还是占位符（含中文或为空）。", file=sys.stderr)
        print("请去控制台「应用管理 → 应用概览 → SDK密钥」点小眼睛，复制真实密钥。", file=sys.stderr)
        return 1
    if not (100000000 <= args.sdkappid <= 1999999999):
        print("SDKAppID 不像真的（应为十位数字，通常以 1400 开头）。", file=sys.stderr)
        print("你填的是：%s" % args.sdkappid, file=sys.stderr)
        return 1
    # 防呆二：用户名含非法字符
    bad = [u for u in (x.strip() for x in args.users.split(",")) if u and not all(
        (ch.isalnum() or ch in "_-") for ch in u)]
    if bad:
        print("userId 只能用字母、数字、下划线、连字符：%s" % ", ".join(bad), file=sys.stderr)
        return 1

    users = [u.strip() for u in args.users.split(",") if u.strip()]
    print("SDKAppID : %s" % args.sdkappid)
    print("有效期   : %s 秒（到 %s）" % (
        args.expire, time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(time.time() + args.expire))))
    print("-" * 60)
    for u in users:
        print("userId   : %s" % u)
        print("userSig  : %s" % gen_usersig(args.sdkappid, args.key, u, args.expire))
        print("-" * 60)
    print("把上面每个 userId / userSig 分别填到 tools/trtc-room.html 里（开两个浏览器标签）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
