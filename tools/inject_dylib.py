#!/usr/bin/env python3
"""给 iOS Mach-O 可执行文件注入 LC_LOAD_DYLIB。

用法: python3 tools/inject_dylib.py <app_binary> <dylib_install_name>
"""
import sys


def load_binary(path):
    import lief

    # 兼容不同 lief 版本的入口
    if hasattr(lief, "MachO") and hasattr(lief.MachO, "parse"):
        fat = lief.MachO.parse(path)
        if hasattr(fat, "at"):
            bin_ = fat.at(0)
        else:  # 老版本返回 list
            bin_ = fat[0] if isinstance(fat, list) else fat
        return bin_
    return lief.parse(path)


def save_binary(bin_, path):
    bin_.write(path)


def get_libs(b):
    for attr in ("libraries", "dylibs"):
        if hasattr(b, attr):
            return list(getattr(b, attr))
    return []


def main():
    if len(sys.argv) < 3:
        print("usage: inject_dylib.py <binary> <install_name>", file=sys.stderr)
        return 2

    binary_path, dylib_name = sys.argv[1], sys.argv[2]

    bin_ = load_binary(binary_path)
    if bin_ is None:
        print(f"[inject] 无法解析 {binary_path}", file=sys.stderr)
        return 1

    existing = [d.name for d in get_libs(bin_)]
    print("[inject] 现有 dylibs:", len(existing))
    if dylib_name in existing:
        print("[inject] 已存在，跳过:", dylib_name)
        return 0

    bin_.add_library(dylib_name)
    save_binary(bin_, binary_path)

    check = load_binary(binary_path)
    names = [d.name for d in get_libs(check)]
    ok = dylib_name in names
    print("[inject] 注入结果:", "OK" if ok else "FAILED")
    print("[inject] 最后 3 条:", names[-3:])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
