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
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DSH_VERSION = "0.3.0-rc.2"

# 内置插件白名单：只随包分发当前 DSH 运行环境实际启用的插件（与
# /root/.dsh/profiles/web 的 dsh.profile.bundles 对齐）。extras 里其余插件在
# 打包时从 manifest 与 rootfs 一并移除，旧安装启动时由 manifest.removed 清掉。
KEEP_BUNDLES = {
    "@dsh-external/dsh-super-injector",
    "@liustack/modlens",
    "@liustack/modsearch",
    "@nanmicoder/dsh-agent-teams",
    "@xmanrui/dsh-im",
    "@yejiming/dsh-data-agent",
    "agentero-dsh",
    "deep-view",
    "dsh-context",
    "dsh-craft-anything",
    "dsh-ego-browser",
    "dsh-guizang-design",
    "dsh-market-pro",
    "dsh-plugin-openmotion-local",
    "dsh-prompt-switcher",
    "dsh-rea",
    "dsh-stack",
    "local-relay-protocol",
    "local-auto-compact",
    "local-dsh-apk",
    "local-dshcard",
    "local-fanqie-writer",
    "yeqiu-armor",
}
# 非 bundle 插件：image-motion 和 prompt-inject 由 bundled-content.mjs 的
# cordis.patch.yml 插入行按包名加载；dshcard 是角色卡插件本体（按文件路径插入）。
KEEP_NON_BUNDLES = {
    "local-image-motion",
    "dshcard",
    "@wasd258/dsh-prompt-inject",
}
# DSH Go 原生插件：由 bundled-content.mjs 软链到 $DSH_HOME/dsh-go/plugins。
KEEP_NATIVE_PLUGINS = {
    "local-dsh-apk",
    "local-dshcard",
    "local-fanqie-writer",
    "local-image-motion",
    "dsh-prompt-switcher",
}
# 仓库早期新增、当前运行环境并未启用的插件：旧安装的 profile 可能还留着，
# 写进 manifest.removed 让 bundled-content.mjs 在启动时清掉并删除软链。
REMOVED_LOCAL_PLUGINS = {
    "local-thinking-mode",
    "local-long-memory",
    "local-model-policy",
}


def current_dsh_version():
    """本仓库运行时锁定的 DSH 版本。

    优先读环境变量（CI 可覆盖），其次解析 runtime/build-runtime.sh 里的
    DSH_VERSION 默认值；extras.tar.xz 里带的 manifest.dshVersion 只是打包时的
    快照，可能落后于当前运行时，因此 bake 时必须以这里为准重写 manifest。
    """
    override = os.environ.get("DSH_VERSION", "").strip()
    if override:
        return override
    script = os.path.join(REPO_ROOT, "runtime", "build-runtime.sh")
    try:
        with open(script, "r", encoding="utf-8") as source:
            text = source.read()
    except OSError:
        return DEFAULT_DSH_VERSION
    match = re.search(r'^DSH_VERSION="\$\{DSH_VERSION:-([^}"]+)\}"', text, re.M)
    if match is None:
        match = re.search(r'^DSH_VERSION=([^\s#]+)', text, re.M)
    if match is None:
        return DEFAULT_DSH_VERSION
    value = match.group(1).strip().strip('"\'')
    return value or DEFAULT_DSH_VERSION


def package_dirs(node_modules):
    """列出 node_modules 下（含 @scope）带 package.json 的包目录 (相对名, 绝对路径)。"""
    out = []
    if not os.path.isdir(node_modules):
        return out
    for entry in sorted(os.listdir(node_modules)):
        root = os.path.join(node_modules, entry)
        if entry.startswith("@") and os.path.isdir(root):
            for child in sorted(os.listdir(root)):
                directory = os.path.join(root, child)
                if os.path.isfile(os.path.join(directory, "package.json")):
                    out.append((entry + "/" + child, directory))
        elif os.path.isfile(os.path.join(root, "package.json")):
            out.append((entry, root))
    return out


def apply_overrides(target, overrides):
    """把仓库 ci/overrides 应用到 bundled 目录。

    带 package.json 的插件按完整包替换（先删旧目录再复制，避免新版删掉的文件
    在旧版里残留）；只含部分文件的目录（如 dsh-prompt-switcher 的单文件修复）
    逐文件覆盖。
    """
    node_modules = os.path.join(target, "node_modules")
    full = set()
    for name, src in package_dirs(os.path.join(overrides, "node_modules")):
        dst = os.path.join(node_modules, name)
        if os.path.commonpath([node_modules, dst]) != node_modules:
            raise SystemExit("bake_extras: unsafe override package path " + name)
        if os.path.lexists(dst):
            if os.path.isdir(dst) and not os.path.islink(dst):
                shutil.rmtree(dst)
            else:
                os.unlink(dst)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copytree(src, dst, symlinks=True)
        full.add(os.path.abspath(src))
    for walk_root, walk_dirs, walk_files in os.walk(overrides):
        absolute = os.path.abspath(walk_root)
        if any(absolute == d or absolute.startswith(d + os.sep) for d in full):
            walk_dirs[:] = []
            continue
        for filename in walk_files:
            src = os.path.join(walk_root, filename)
            relative = os.path.relpath(src, overrides)
            dst = os.path.join(target, relative)
            if os.path.commonpath([target, os.path.abspath(dst)]) != os.path.abspath(target):
                raise SystemExit("bake_extras: unsafe override path " + relative)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)


def local_bundles(node_modules):
    """列出 ci/overrides/node_modules 下的本地插件 (name, version)。

    只认带 package.json、且声明 dsh.bundle 的目录；name 必须等于
    相对目录路径，manifest 里的名字才能对上 bundled-content.mjs 链接的 node_modules/<name>。
    """
    plugins = []
    for relative, directory in package_dirs(node_modules):
        with open(os.path.join(directory, "package.json"), "rb") as f:
            meta = json.load(f)
        dsh = meta.get("dsh")
        if not (isinstance(dsh, dict) and dsh.get("bundle") not in (None, False)):
            continue
        name = meta.get("name")
        version = meta.get("version")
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


def bake_bundled_plugins(target, overrides, bundles, dsh_version=None):
    """应用仓库 overrides，并按当前 DSH 运行环境的插件白名单重建 manifest 条目。

    返回需要从 node_modules 删除的插件名集合；manifest 写回由调用方负责。
    """
    if not dsh_version:
        dsh_version = current_dsh_version()
    # 仓库内的受控覆写：修正内置插件缺陷，每次打包时覆盖同样的 extras 版本。
    if os.path.isdir(overrides):
        apply_overrides(target, overrides)

    original_names = set()
    for key in ("bundles", "nonBundles"):
        original_names.update(
            entry.get("name") for entry in bundles.get(key, [])
            if isinstance(entry, dict) and isinstance(entry.get("name"), str)
        )
    original_names.update(
        name for name in bundles.get("nativePlugins", []) if isinstance(name, str)
    )

    # 仓库里的本地插件（覆写 + 新增）也要进 manifest，否则启动时不会被挂载。
    local = local_bundles(os.path.join(overrides, "node_modules"))
    local_names = {name for name, _ in local}
    keep_bundles = KEEP_BUNDLES | local_names
    keep_non_bundles = set(KEEP_NON_BUNDLES)
    keep_names = keep_bundles | keep_non_bundles

    bundles["bundles"] = [
        entry for entry in bundles.get("bundles", [])
        if entry.get("name") in keep_bundles
    ]
    bundles["nonBundles"] = [
        entry for entry in bundles.get("nonBundles", [])
        if entry.get("name") in keep_non_bundles
    ]
    bundles["nativePlugins"] = [
        name for name in bundles.get("nativePlugins", [])
        if name in KEEP_NATIVE_PLUGINS
    ]
    compat = bundles.setdefault("compat", {})
    compat = {
        key: value for key, value in compat.items()
        if key.rsplit("@", 1)[0] in keep_names
    }
    bundles["compat"] = compat
    # extras 的 manifest 可能由旧版运行时导出；当前构建实际打包的 DSH 版本以
    # runtime/build-runtime.sh 为准，否则新引擎会把内置插件按旧的上界拒载。
    bundles["dshVersion"] = dsh_version
    entries = bundles["bundles"]

    def add_compat(name, version):
        if not isinstance(dsh_version, str) or not dsh_version:
            return
        key = f"{name}@{version}"
        versions = compat.get(key) if isinstance(compat.get(key), list) else []
        if dsh_version not in versions:
            versions.append(dsh_version)
        compat[key] = versions

    for name, version in local:
        existing = next((entry for entry in entries if entry.get("name") == name), None)
        if existing is None:
            entries.append({"name": name, "version": version})
        else:
            existing["version"] = version
        # 本地插件同样写 compatibility.json 的版本豁免，避免被 engines.dsh 上界拒绝加载。
        add_compat(name, version)

    non_entries = bundles["nonBundles"]
    for name in sorted(keep_non_bundles):
        if name == "dshcard":
            # 角色卡插件本体放在 bundled/dshcard，不在 node_modules 里；
            # 保留旧 manifest 的占位条目，兼容旧版本 profile 的解析。
            if not any(entry.get("name") == "dshcard" for entry in non_entries):
                non_entries.append({"name": "dshcard", "version": "1.0.0"})
            continue
        package_json = os.path.join(target, "node_modules", name, "package.json")
        if not os.path.isfile(package_json):
            raise SystemExit("bake_extras: non-bundle plugin missing from rootfs: " + name)
        with open(package_json, "rb") as f:
            meta = json.load(f)
        version = meta.get("version")
        if not isinstance(version, str) or not version:
            raise SystemExit("bake_extras: plugin " + name + " has no version")
        existing = next((entry for entry in non_entries if entry.get("name") == name), None)
        if existing is None:
            non_entries.append({"name": name, "version": version})
        else:
            existing["version"] = version
        add_compat(name, version)

    # 所有保留的插件都获得当前 DSH 精确版本豁免：extras 里大量第三方/本地包
    # 的 engines.dsh 上界写死在旧版本，只有 compatibility.json 豁免能让它们在
    # 新引擎里继续加载（dsh-go 原生界面的 dshGo 清单也依赖 bundle 被接受）。
    for entry in entries + non_entries:
        name = entry.get("name")
        version = entry.get("version")
        if isinstance(name, str) and isinstance(version, str):
            add_compat(name, version)

    present = {entry.get("name") for entry in entries}
    missing = sorted(keep_bundles - present)
    if missing:
        raise SystemExit("bake_extras: required bundles missing from extras: " + ", ".join(missing))
    for name, _ in local:
        if not os.path.isdir(os.path.join(target, "node_modules", name)):
            raise SystemExit("bake_extras: local bundle has no node_modules copy: " + name)

    removed_names = (original_names - keep_names) | REMOVED_LOCAL_PLUGINS
    bundles["removed"] = sorted(
        (set(bundles.get("removed", [])) | removed_names) - keep_names
    )
    return removed_names


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("runtime_assets", help="runtime/out/<abi>/assets/runtime")
    ap.add_argument("extras", help="extras.tar.xz with opt/dsh-go/bundled")
    args = ap.parse_args()

    dsh_version = current_dsh_version()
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

        overrides = os.path.join(os.path.dirname(os.path.abspath(__file__)), "overrides")
        removed_names = bake_bundled_plugins(target, overrides, bundles, dsh_version)
        with open(manifest_path, "w", encoding="utf-8") as f:
            json.dump(bundles, f, ensure_ascii=False, indent=1)
            f.write("\n")

        node_modules = os.path.join(target, "node_modules")
        for name in sorted(removed_names):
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
            f"bake_extras: DSH {dsh_version}, {len(skills)} skills, {len(bundles.get('bundles', []))} bundles, "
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
