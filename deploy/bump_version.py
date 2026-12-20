#!/usr/bin/env python3
"""管理猫腻签的 App 版本号。

版本号唯一来源：Feather.xcconfig 中的 FEATHER_PROJECT_VERSION。
App「我的」页读取 Info.plist 的 CFBundleShortVersionString（由该值生成）显示。

用法：
  python deploy/bump_version.py              # patch +1：0.0.1 -> 0.0.2（每次打包用）
  python deploy/bump_version.py --set 1.0.0  # 指定版本（正式发布用）
  python deploy/bump_version.py --print      # 只打印当前版本

通常在打包推送时通过 push_via_api.py 的 --bump-version / --set-version 调用，
本脚本也可单独运行后自行 git commit。
"""
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(REPO_ROOT, "Feather.xcconfig")
KEY = "FEATHER_PROJECT_VERSION"
PATTERN = re.compile(r"^(%s\s*=\s*)(\d+\.\d+\.\d+)" % KEY, re.M)


def read_version():
    with open(CONFIG, "r", encoding="utf-8") as f:
        text = f.read()
    m = PATTERN.search(text)
    if not m:
        raise RuntimeError("未找到 %s in %s" % (KEY, CONFIG))
    return m.group(2)


def write_version(version):
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError("版本号格式须为 x.y.z，收到: %s" % version)
    with open(CONFIG, "r", encoding="utf-8") as f:
        text = f.read()
    new_text, n = PATTERN.subn(lambda m: m.group(1) + version, text, count=1)
    if n != 1:
        raise RuntimeError("版本号写入失败（匹配数 %d）" % n)
    with open(CONFIG, "w", encoding="utf-8", newline="") as f:
        f.write(new_text)
    return version


def bump_patch(version):
    major, minor, patch = (int(x) for x in version.split("."))
    return "%d.%d.%d" % (major, minor, patch + 1)


def main():
    args = sys.argv[1:]
    current = read_version()
    if "--print" in args:
        print(current)
        return
    if "--set" in args:
        idx = args.index("--set")
        if idx + 1 >= len(args):
            raise SystemExit("--set 后需跟版本号，例如 --set 1.0.0")
        target = args[idx + 1]
    else:
        target = bump_patch(current)
    write_version(target)
    print("%s -> %s" % (current, target))


if __name__ == "__main__":
    main()
