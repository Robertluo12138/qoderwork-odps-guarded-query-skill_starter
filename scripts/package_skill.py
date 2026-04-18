#!/usr/bin/env python3

"""
这个脚本只用 Python 标准库完成打包，不依赖任何第三方库。

它支持两种模式：

1. public
   只打公开样板仓库，不包含 private_knowledge 里的真实内容、
   config/local.env 和任何运行产物。

2. internal
   打当前机器上的内部使用包，要求 private_knowledge 真实文件和
   config/local.env 已经存在，但仍然排除 outputs 下的运行产物。
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="为 QoderWork ODPS Guarded Query Skill 生成 public / internal zip 包。"
    )
    parser.add_argument(
        "--mode",
        choices=("public", "internal"),
        required=True,
        help="public 只打公开样板；internal 打当前机器上的内部使用包。",
    )
    return parser.parse_args()


def find_version(changelog_path: Path) -> str:
    content = changelog_path.read_text(encoding="utf-8")
    match = re.search(
        r"^##\s+v?(\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?)\s*$",
        content,
        flags=re.MULTILINE,
    )
    if not match:
        raise ValueError("没有在 CHANGELOG.md 中找到形如 v0.2.1-public-demo 的版本号。")
    return match.group(1)


def ensure_internal_ready(root: Path) -> None:
    """internal 包必须带真实私有知识，否则打出来没有意义。"""

    required_files = [
        root / "config" / "local.env",
        root / "private_knowledge" / "TABLE_INDEX.private.md",
        root / "private_knowledge" / "METRIC_REGISTRY.private.md",
        root / "private_knowledge" / "SENSITIVE_FIELD_POLICY.private.md",
    ]
    missing = [path for path in required_files if not path.exists()]

    table_card_dir = root / "private_knowledge" / "table_cards"
    table_card_count = len(list(table_card_dir.glob("*.private.md")))
    if table_card_count == 0:
        missing.append(table_card_dir / "*.private.md")

    if missing:
        details = "\n".join(f"- {path}" for path in missing)
        raise FileNotFoundError(
            "internal 模式要求真实私有知识和本地配置都已存在，以下项目缺失：\n"
            f"{details}"
        )


def should_exclude(relative_path: Path, mode: str) -> bool:
    """统一管理排除逻辑，避免 public / internal 两种模式判断散落各处。"""

    path_text = relative_path.as_posix()
    name = relative_path.name

    # 这些目录和文件属于本地运行痕迹，两个模式都不应该打进去。
    common_prefixes = (
        "artifacts/",
        "dist/",
        ".venv/",
        "__pycache__/",
    )
    if path_text.startswith(common_prefixes):
        return True

    # outputs 里只保留 .gitkeep，其他运行结果都不打包。
    if path_text.startswith("outputs/") and name != ".gitkeep":
        return True

    # Python 缓存、系统垃圾文件、git 元数据都不需要进 zip。
    if name in {".DS_Store"}:
        return True
    if name in {"Thumbs.db"}:
        return True
    if ".git/" in path_text or path_text.startswith(".git/"):
        return True
    if name.endswith(".pyc"):
        return True
    if name.endswith((".swp", ".tmp", ".bak")):
        return True
    if name.endswith("~"):
        return True

    # public 包不能带真实私有内容和 local.env。
    if mode == "public":
        if name == "local.env":
            return True
        if name.endswith(".private.md"):
            return True

    return False


def iter_files(root: Path, mode: str) -> list[Path]:
    candidates: list[Path] = []
    for path in root.rglob("*"):
        if path.is_dir():
            continue
        relative = path.relative_to(root)
        if should_exclude(relative, mode):
            continue
        candidates.append(path)
    return sorted(candidates)


def build_archive(root: Path, mode: str, version: str) -> Path:
    archive_root_name = root.name.replace("_", "-")
    dist_dir = root / "dist"
    dist_dir.mkdir(parents=True, exist_ok=True)

    # 当前 public demo 版本名本身已经带了 public-demo 后缀，
    # 所以这里不要再额外拼一次 -public，避免出现
    # qoderwork-...-v0.2.1-public-demo-public.zip 这种重复命名。
    if mode == "public" and version.endswith("public-demo"):
        archive_name = f"{archive_root_name}-v{version}.zip"
    else:
        archive_name = f"{archive_root_name}-v{version}-{mode}.zip"

    archive_path = dist_dir / archive_name

    files = iter_files(root, mode)

    with ZipFile(archive_path, "w", compression=ZIP_DEFLATED) as zip_file:
        for path in files:
            relative = path.relative_to(root)
            archive_member = Path(archive_root_name) / relative
            zip_file.write(path, archive_member.as_posix())

    return archive_path


def main() -> int:
    args = parse_args()
    root = Path(__file__).resolve().parent.parent

    try:
        version = find_version(root / "CHANGELOG.md")
        if args.mode == "internal":
            ensure_internal_ready(root)
        archive_path = build_archive(root, args.mode, version)
    except Exception as exc:  # noqa: BLE001
        print(f"[ERROR] 打包失败：{exc}", file=sys.stderr)
        return 1

    print(f"[OK] 打包完成：{archive_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
