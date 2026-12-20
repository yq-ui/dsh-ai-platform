#!/usr/bin/env python3
"""把内置的技能/插件/工具包（extras.tar.xz）合进运行时 rootfs 的引擎层。

只在 CI 调用：产物仍是普通 rootfs 归档，App 首次安装或引擎升级时照常解压。
extras 解包后必须带 opt/dsh-go/bundled/manifest.json；这个目录位于引擎层，
所以旧安装升级 APK 时也会随 /opt/dsh-go 一起被替换。
"""
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile

# 用户在插件列表里明确划掉、不再随包分发的内置插件。
# 名称取自 extras 的 manifest.json（bundles / nativePlugins）。
EXCLUDED_PLUGINS = {
    "dsh-transcript-import",
    "dsh-wechat-claw",
    "local-ai-group",
    "local-bot-team",
    "local-hubcodex-balance",
    "local-team-prompt",
    "@cocofhu/anime-find",
    "ds-bot",
    "dsh-ops",
}


def local_bundles(node_modules):
    """列出 ci/overrides/node_modules 下的本地插件 (name, version)。

    只认带 package.json、且声明 dsh.bundle 或带 cordis.patch.yml 的目录；name 必须等于
    相对目录路径，manifest 里的名字才能对上 bundled-content.mjs 链接的 node_modules/<name>。
    """
    plugins = []
    if not os.path.isdir(node_modules):
        return plugins
    for entry in sorted(os.listdir(node_modules)):
        root = os.path.join(node_modules, entry)
        if entry.startswith("@"):
            candidates = [os.path.join(root, child) for child in sorted(os.listdir(root))] if os.path.isdir(root) else []
        else:
            candidates = [root]
        for directory in candidates:
            package_json = os.path.join(directory, "package.json")
            if not os.path.isfile(package_json):
                continue
            with open(package_json, "rb") as f:
                meta = json.load(f)
            dsh = meta.get("dsh")
            has_bundle = isinstance(dsh, dict) and dsh.get("bundle") not in (None, False)
            if not has_bundle and not os.path.isfile(os.path.join(directory, "cordis.patch.yml")):
                continue
            name = meta.get("name")
            version = meta.get("version")
            relative = os.path.relpath(directory, node_modules).replace(os.sep, "/")
            if name != relative:
                raise SystemExit(f"bake_extras: plugin dir {relative} != package name {name!r}")
            if not isinstance(version, str) or not version:
                raise SystemExit(f"bake_extras: plugin {relative} has no version")
            plugins.append((name, version))
    return plugins


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def write_skill_fingerprints(target):
    """与 runtime/boot/bundled-content.mjs 的 skillFingerprint 保持同一算法。"""
    root = os.path.join(target, "skills")
    skills = {}
    for name in sorted(os.listdir(root)):
        directory = os.path.join(root, name)
        if not os.path.isfile(os.path.join(directory, "SKILL.md")):
            continue
        files = []
        for walk_root, _, walk_files in os.walk(directory):
            for filename in walk_files:
                if filename == ".dsh-bundled":
                    continue
                files.append(os.path.relpath(os.path.join(walk_root, filename), directory).replace(os.sep, "/"))
        files.sort()
        aggregate = hashlib.sha256()
        for relative in files:
            aggregate.update(relative.encode("utf-8") + b"\0")
            with open(os.path.join(directory, relative), "rb") as source:
                aggregate.update(source.read())
            aggregate.update(b"\0")
        skills[name] = {"files": files, "fp": aggregate.hexdigest()[:24]}
    with open(os.path.join(root, ".dsh-bundled-fingerprints.json"), "w", encoding="utf-8") as out:
        json.dump({"schema": 1, "skills": skills}, out, ensure_ascii=False, separators=(",", ":"))


def drain(command, sink):
    p = subprocess.Popen(command, stdout=subprocess.PIPE)
    h = hashlib.sha256()
    size = 0
    while True:
        b = p.stdout.read(1 << 20)
        if not b:
            break
        sink.write(b)
        h.update(b)
        size += len(b)
    p.stdout.close()
    if p.wait() != 0:
        raise SystemExit(f"command failed: {' '.join(command)}")
    return h.hexdigest(), size


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("runtime_assets", help="runtime/out/<abi>/assets/runtime")
    ap.add_argument("extras", help="extras.tar.xz with opt/dsh-go/bundled")
    args = ap.parse_args()

    runtime_dir = os.path.abspath(args.runtime_assets)
    with open(os.path.join(runtime_dir, "manifest.json"), "rb") as f:
        manifest = json.load(f)
    if manifest.get("schema", 1) != 1:
        raise SystemExit("bake_extras: only schema 1 (single rootfs) is supported")
    archive_name = manifest["rootfs"]
    archive = os.path.join(runtime_dir, archive_name)
    if not os.path.isfile(archive):
        raise SystemExit(f"bake_extras: no rootfs archive {archive}")

    with tempfile.TemporaryDirectory(prefix="dsh-extras-") as tmp:
        rootfs = os.path.join(tmp, "rootfs")
        os.makedirs(rootfs)
        with tarfile.open(archive, "r:*") as tar:
            tar.extractall(rootfs, filter="tar")
        with tarfile.open(args.extras, "r:*") as tar:
            members = tar.getmembers()
            need = "opt/dsh-go/bundled/manifest.json"
            # 先做严格前缀与 .. 校验；lstrip("./") 会把 "../opt/..." 也剥成合法前缀，
            # 不能用于这种安全检查。
            names = set()
            for member in members:
                name = member.name
                while name.startswith("./"):
                    name = name[2:]
                parts = [p for p in name.split("/") if p]
                if ".." in parts or name.startswith("/"):
                    raise SystemExit("bake_extras: unsafe extras path " + member.name)
                if name != "opt/dsh-go/bundled" and not name.startswith("opt/dsh-go/bundled/"):
                    raise SystemExit("bake_extras: unexpected extras path " + member.name)
                names.add(name)
            if need not in names:
                raise SystemExit("bake_extras: extras has no " + need)
            tar.extractall(rootfs, filter="tar")

        target = os.path.join(rootfs, "opt/dsh-go/bundled")
        manifest_path = os.path.join(target, "manifest.json")
        with open(manifest_path, "rb") as f:
            bundles = json.load(f)

        # 仓库内的受控覆写：修正内置插件缺陷，每次打包时覆盖同样的 extras 版本。
        overrides = os.path.join(os.path.dirname(os.path.abspath(__file__)), "overrides")
        if os.path.isdir(overrides):
            for walk_root, _, walk_files in os.walk(overrides):
                for filename in walk_files:
                    src = os.path.join(walk_root, filename)
                    dst = os.path.join(target, os.path.relpath(src, overrides))
                    os.makedirs(os.path.dirname(dst), exist_ok=True)
                    shutil.copy2(src, dst)

        for key in ("bundles", "nonBundles"):
            bundles[key] = [
                entry for entry in bundles.get(key, [])
                if entry.get("name") not in EXCLUDED_PLUGINS
            ]
        bundles["nativePlugins"] = [
            name for name in bundles.get("nativePlugins", [])
            if name not in EXCLUDED_PLUGINS
        ]
        bundles["compat"] = {
            key: value for key, value in bundles.get("compat", {}).items()
            if key.rsplit("@", 1)[0] not in EXCLUDED_PLUGINS
        }
        bundles["removed"] = sorted(set(bundles.get("removed", [])) | EXCLUDED_PLUGINS)
        # 仓库里的本地插件（覆写 + 新增）也要进 manifest，否则启动时不会被挂载。
        entries = bundles.setdefault("bundles", [])
        local = local_bundles(os.path.join(overrides, "node_modules"))
        compat = bundles.setdefault("compat", {})
        dsh_version = bundles.get("dshVersion")
        for name, version in local:
            if name in EXCLUDED_PLUGINS:
                continue
            existing = next((entry for entry in entries if entry.get("name") == name), None)
            if existing is None:
                entries.append({"name": name, "version": version})
            else:
                existing["version"] = version
            # 本地插件同样写 compatibility.json 的版本豁免，避免被 engines.dsh 上界拒绝加载。
            if isinstance(dsh_version, str) and dsh_version:
                key = f"{name}@{version}"
                versions = compat.get(key) if isinstance(compat.get(key), list) else []
                if dsh_version not in versions:
                    versions.append(dsh_version)
                compat[key] = versions
        local_names = {name for name, _ in local if name not in EXCLUDED_PLUGINS}
        bundles["removed"] = [name for name in bundles["removed"] if name not in local_names]
        with open(manifest_path, "w", encoding="utf-8") as f:
            json.dump(bundles, f, ensure_ascii=False, indent=1)
            f.write("\n")

        node_modules = os.path.join(target, "node_modules")
        for name in EXCLUDED_PLUGINS:
            package_path = os.path.join(node_modules, name)
            if os.path.commonpath([node_modules, package_path]) != node_modules:
                raise SystemExit("bake_extras: unsafe excluded package path " + name)
            if os.path.isdir(package_path) and not os.path.islink(package_path):
                shutil.rmtree(package_path)
        skills = [
            d for d in os.listdir(os.path.join(target, "skills"))
            if os.path.isfile(os.path.join(target, "skills", d, "SKILL.md"))
        ]
        write_skill_fingerprints(target)
        print(
            f"bake_extras: {len(skills)} skills, {len(bundles.get('bundles', []))} bundles, "
            f"{len(bundles.get('nonBundles', []))} non-bundle plugins, "
            f"{len(bundles.get('nativePlugins', []))} native plugins",
            flush=True,
        )
        for probe in ("tools/bin/frida", "tools/bin/jadx", "tools/bin/r2", "tools/bin/ghidraRun", "tools/bin/apktool"):
            if not os.path.exists(os.path.join(target, probe)):
                raise SystemExit("bake_extras: missing " + probe)

        new_archive = os.path.join(tmp, "rootfs-new.tar.xz")
        tar_cmd = [
            "tar", "-C", rootfs, "--numeric-owner", "--owner=0", "--group=0", "--sort=name", "-cf", "-", ".",
        ]
        with open(new_archive, "wb") as out:
            p1 = subprocess.Popen(tar_cmd, stdout=subprocess.PIPE)
            p2 = subprocess.Popen(["xz", "-T4", "-6", "-c"], stdin=p1.stdout, stdout=out)
            p1.stdout.close()
            if p2.wait() != 0 or p1.wait() != 0:
                raise SystemExit("bake_extras: tar/xz failed")
        compressed = sha256_file(new_archive)
        compressed_bytes = os.path.getsize(new_archive)
        tar_sha, tar_bytes = drain(["xz", "-dc", new_archive], open(os.devnull, "wb"))
        shutil.move(new_archive, archive)
        manifest["rootfsSha256"] = compressed
        manifest["rootfsBytes"] = compressed_bytes
        manifest["tarSha256"] = tar_sha
        manifest["tarBytes"] = tar_bytes
        manifest["uncompressedBytes"] = tar_bytes
        with open(os.path.join(runtime_dir, "manifest.json"), "w") as f:
            json.dump(manifest, f, indent=1)
            f.write("\n")
        print(
            f"bake_extras: rootfs {compressed_bytes} bytes, tar {tar_bytes} bytes, sha256 {compressed}",
            flush=True,
        )


if __name__ == "__main__":
    main()
