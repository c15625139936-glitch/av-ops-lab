#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
gen_live_url.py —— 云直播 CSS 推流/播放地址生成器（TypeA 鉴权）

零依赖，只用标准库。

用法：
  # 只出推流地址（用腾讯云默认测试推流域名也行）
  python3 tools/gen_live_url.py --push-domain push.example.com \
      --stream livetest --key YOURKEY

  # 推流 + 播放（四种协议全出）
  python3 tools/gen_live_url.py --push-domain push.example.com \
      --play-domain play.example.com --stream livetest --key YOURKEY

  # 出转码流地址（StreamName 自动拼 _480p）
  python3 tools/gen_live_url.py --push-domain push.example.com \
      --play-domain play.example.com --stream livetest --key YOURKEY \
      --transcode 480p

  # 指定有效期秒数（默认 3600），或直接指定过期时间戳
  python3 tools/gen_live_url.py ... --expire 86400
  python3 tools/gen_live_url.py ... --at 1798732800

公式（官方《自主拼装直播 URL》）：
  txTime   = 过期时间戳的十六进制，大写
  txSecret = MD5(KEY + StreamName + txTime)
"""

import argparse
import hashlib
import re
import sys
import time

BAD_CHARS = re.compile(r'[^A-Za-z0-9\-]')


def die(msg):
    print("[错误] %s" % msg, file=sys.stderr)
    print("      用 --help 看用法。", file=sys.stderr)
    sys.exit(2)


def check_token(name, value):
    """AppName / StreamName / 模板名只允许英文字母、数字、连字符。"""
    if not value:
        die("%s 不能为空" % name)
    if BAD_CHARS.search(value):
        die("%s 「%s」含非法字符。官方要求仅支持英文字母、数字和符号；"
            "特别注意不要用下划线 _（会被当成转码模板名分隔符）" % (name, value))


def check_key(key):
    if not key:
        die("--key 不能为空。去 云直播控制台 → 域名管理 → 选中域名 → 管理 → 推流配置 "
            "查看推流鉴权 KEY（或播放域名的 播放鉴权 KEY）")
    if any(ord(c) > 127 for c in key):
        die("--key 里含中文或全角字符，你多半贴了占位符。"
            "真实 KEY 是一串 32 位十六进制。")


def perm_str(ts):
    """过期时间戳 → 大写十六进制。"""
    return format(int(ts), 'X')


def make_secret(key, stream_name, tx_time):
    """txSecret = MD5(key + StreamName + txTime)，小写十六进制。"""
    return hashlib.md5((key + stream_name + tx_time).encode('utf-8')).hexdigest()


def main():
    ap = argparse.ArgumentParser(description="云直播 CSS 推流/播放地址生成器")
    ap.add_argument('--push-domain', required=True,
                    help="推流域名，如 push.example.com（也可用腾讯云默认测试域名 xxx.livepush.myqcloud.com）")
    ap.add_argument('--play-domain', default='',
                    help="播放域名，如 play.example.com；不给就只出推流地址")
    ap.add_argument('--app', default='live', help="AppName，默认 live")
    ap.add_argument('--stream', required=True, help="StreamName（流 ID），不要带下划线")
    ap.add_argument('--key', required=True, help="鉴权 KEY（推流和播放可以是同一个，也可以是两个）")
    ap.add_argument('--play-key', default='',
                    help="播放鉴权 KEY；不给则复用 --key")
    ap.add_argument('--expire', type=int, default=3600,
                    help="有效期秒数，默认 3600（1 小时）")
    ap.add_argument('--at', type=int, default=0,
                    help="直接指定过期时间戳（秒）；给了就忽略 --expire")
    ap.add_argument('--transcode', default='',
                    help="转码模板名，如 480p；给了就出 StreamName_480p 的播放地址")
    args = ap.parse_args()

    check_key(args.key)
    check_token('AppName', args.app)
    check_token('StreamName', args.stream)
    if args.transcode:
        check_token('转码模板名', args.transcode)

    # 模板名带 _xxx 也算合法，但我们显式拦了 _，所以这里手动拼
    play_stream = args.stream + '_' + args.transcode if args.transcode else args.stream
    tp = args.transcode.strip()

    now = int(time.time())
    at = args.at if args.at > 0 else now + args.expire
    if at <= now:
        die("过期时间 %d 已经过去了（now=%d）" % (at, now))

    tx_time = perm_str(at)
    secret_push = make_secret(args.key, args.stream, tx_time)
    secret_play = make_secret(args.play_key or args.key, play_stream, tx_time)

    line = '=' * 62
    print(line)
    print("云直播 CSS 地址生成（TypeA 鉴权）")
    print(line)
    print("AppName   : %s" % args.app)
    print("StreamName: %s" % args.stream)
    if tp:
        print("转码模板   : %s（播放侧 StreamName 会拼成 %s）" % (tp, play_stream))
    print("过期时间戳 : %d  (%s)" % (at, time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(at))))
    print(line)
    print("【手算过程】")
    print("  1) txTime   = hex(%d) = %s   ← 十六进制，全大写" % (at, tx_time))
    print("  2) txSecret = MD5(\"%s\" + \"%s\" + \"%s\")"
          % (args.key, args.stream, tx_time))
    print("              = %s" % secret_push)
    print(line)

    print("\n【推流地址】RTMP（ffmpeg / OBS 用这个）")
    print("  rtmp://%s/%s/%s?txSecret=%s&txTime=%s"
          % (args.push_domain, args.app, args.stream, secret_push, tx_time))

    if args.play_domain:
        base = "%s/%s/%s" % (args.play_domain, args.app, play_stream)
        print("\n【播放地址】（4 种协议，延迟差的来源）")
        print("  HTTP-FLV   （推荐，2-3s）:")
        print("    http://%s.flv?txSecret=%s&txTime=%s" % (base, secret_play, tx_time))
        print("  WebRTC     （快直播，<1s，需单独开通）:")
        print("    webrtc://%s?txSecret=%s&txTime=%s" % (base, secret_play, tx_time))
        print("  HLS        （Safari/手机，5-10s）:")
        print("    http://%s.m3u8?txSecret=%s&txTime=%s" % (base, secret_play, tx_time))
        print("  RTMP       （不推荐，秒开差）:")
        print("    rtmp://%s?txSecret=%s&txTime=%s" % (base, secret_play, tx_time))
        if tp:
            print("\n  注：以上是转码流（%s）。要播原流，去掉 --transcode 重新生成。" % tp)
    else:
        print("\n（没给 --play-domain，未生成播放地址）")

    print("\n" + line)
    print("提醒：")
    print("  · 推流和播放不能使用同一个域名（官方硬要求）")
    print("  · 过期后推流闪断无法重连，直播场景建议 >= 24 小时")
    print("  · 这个 KEY 是域名级密钥，泄露后去控制台重置")
    print(line)


if __name__ == '__main__':
    main()
