#!/usr/bin/env python3
"""只读检查 Debian ARM64 RootFS tar.xz；不解压、不执行、不写入归档内容。"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import tarfile
from pathlib import PurePosixPath

REQUIRED_FILES = {
    "etc/os-release",
    "var/lib/dpkg/status",
    "bin/bash",
    "usr/bin/apt-get",
    "usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1",
}
MAX_METADATA_BYTES = 4 * 1024 * 1024
AARCH64_ELF_MACHINE = 183


def safe_member_name(name: str) -> str | None:
    normalized = name.removeprefix("./").rstrip("/")
    path = PurePosixPath(normalized)
    if not normalized or path.is_absolute() or any(part in {"", ".", ".."} for part in path.parts):
        return None
    return path.as_posix()


def safe_link_target(member: tarfile.TarInfo, name: str) -> bool:
    if not (member.issym() or member.islnk()):
        return True
    target = PurePosixPath(member.linkname)
    parts = [] if target.is_absolute() or member.islnk() else list(PurePosixPath(name).parent.parts)
    for part in target.parts:
        if part in {"", ".", "/"}:
            continue
        if part == "..":
            if not parts:
                return False
            parts.pop()
        else:
            parts.append(part)
    return bool(parts)


def resolve_member(members: dict[str, tarfile.TarInfo], name: str) -> tarfile.TarInfo | None:
    pending = list(PurePosixPath(name).parts)
    resolved: list[str] = []
    seen: set[str] = set()
    while pending:
        part = pending.pop(0)
        if part in {"", "."}:
            continue
        if part == "..":
            if not resolved:
                return None
            resolved.pop()
            continue
        resolved.append(part)
        candidate = "/".join(resolved)
        member = members.get(candidate)
        if member is None:
            continue
        if member.issym():
            if candidate in seen:
                return None
            seen.add(candidate)
            target = PurePosixPath(member.linkname)
            if target.is_absolute():
                resolved.clear()
            else:
                resolved.pop()
            pending = list(target.parts) + pending
    return members.get("/".join(resolved))


def read_small_regular(tf: tarfile.TarFile, members: dict[str, tarfile.TarInfo], name: str) -> bytes | None:
    member = resolve_member(members, name)
    if member is None or not member.isfile() or member.size > MAX_METADATA_BYTES:
        return None
    stream = tf.extractfile(member)
    return stream.read(MAX_METADATA_BYTES + 1) if stream else None


def is_aarch64_elf(data: bytes | None) -> bool:
    if data is None or len(data) < 20 or data[:4] != b"\x7fELF":
        return False
    if data[4] != 2 or data[5] != 1:
        return False
    return int.from_bytes(data[18:20], "little") == AARCH64_ELF_MACHINE


def parse_fields(data: bytes) -> dict[str, str]:
    text = data.decode("utf-8", errors="replace")
    fields: dict[str, str] = {}
    for line in text.splitlines():
        key, separator, value = line.partition("=")
        if separator and re.fullmatch(r"[A-Za-z0-9_]+", key):
            fields[key] = value.strip().strip('"').strip("'")
    return fields


def audit(path: str, expected_sha256: str | None) -> dict[str, object]:
    digest = hashlib.sha256()
    with open(path, "rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    actual_sha256 = digest.hexdigest()
    hash_matches = expected_sha256 is not None and actual_sha256 == expected_sha256.lower()

    members: dict[str, tarfile.TarInfo] = {}
    unsafe_paths: list[str] = []
    duplicates: list[str] = []
    with tarfile.open(path, mode="r:xz") as tf:
        for member in tf:
            name = safe_member_name(member.name)
            if name is None:
                unsafe_paths.append(member.name)
                continue
            if name in members:
                duplicates.append(name)
                continue
            members[name] = member
            if not safe_link_target(member, name):
                unsafe_paths.append(f"{name} -> {member.linkname}")

        os_release = read_small_regular(tf, members, "etc/os-release")
        dpkg_status = read_small_regular(tf, members, "var/lib/dpkg/status")
        loader = resolve_member(members, "usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1")
        loader_bytes = tf.extractfile(loader).read(64) if loader and loader.isfile() else None

    os_fields = parse_fields(os_release) if os_release else {}
    status_text = dpkg_status.decode("utf-8", errors="replace") if dpkg_status else ""
    architecture_declared = any(
        re.search(r"(?m)^Architecture:\s*arm64\s*$", block)
        for block in status_text.split("\n\n")
    )
    loader_is_aarch64 = is_aarch64_elf(loader_bytes)
    present = sorted(name for name in REQUIRED_FILES if (member := resolve_member(members, name)) is not None and member.isfile())
    missing = sorted(REQUIRED_FILES - set(present))
    version_ok = os_fields.get("VERSION_ID", "").strip('"') == "13"
    architecture_ok = architecture_declared
    archive_ok = not unsafe_paths and not duplicates

    checks = {
        "sha256_matches_expected": hash_matches,
        "expected_sha256_supplied": expected_sha256 is not None,
        "archive_paths_safe": archive_ok,
        "debian_13": version_ok,
        "arm64_package_metadata": architecture_ok,
        "aarch64_elf_loader": loader_is_aarch64,
        "required_files_present": not missing,
        "valid_dpkg_database": dpkg_status is not None and len(dpkg_status) <= MAX_METADATA_BYTES,
    }
    return {
        "archive": path,
        "sha256": actual_sha256,
        "expected_sha256": expected_sha256,
        "archive_format": "tar.xz",
        "release": {key: os_fields.get(key) for key in ("ID", "VERSION_ID", "VERSION_CODENAME")},
        "arm64_package_metadata": architecture_ok,
        "required_files_present": present,
        "missing_required_files": missing,
        "unsafe_paths": unsafe_paths[:20],
        "duplicate_paths": duplicates[:20],
        "checks": checks,
        "archive_checks_passed": bool(expected_sha256 and all(checks.values())),
        "publisher_authenticity_verified": False,
        "eligible_for_install": False,
        "scope": "只读归档检查；未解压、未执行归档文件。仅匹配调用者提供的摘要不能证明来源真实性；需要独立可信来源或已验证签名。",
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", help="RootFS .tar.xz 文件路径")
    parser.add_argument("--expected-sha256", help="从可信发布渠道独立取得的 64 位 SHA-256")
    args = parser.parse_args()
    if args.expected_sha256 and not re.fullmatch(r"[0-9a-fA-F]{64}", args.expected_sha256):
        parser.error("--expected-sha256 必须是 64 位十六进制 SHA-256")
    try:
        result = audit(args.archive, args.expected_sha256)
    except (OSError, tarfile.TarError, EOFError, lzma_error()) as error:
        print(json.dumps({"error": type(error).__name__, "detail": str(error)}, ensure_ascii=False), file=sys.stderr)
        return 2
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result["archive_checks_passed"] else 1


def lzma_error():
    import lzma

    return lzma.LZMAError


if __name__ == "__main__":
    raise SystemExit(main())
