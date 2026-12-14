# 依赖审计（Phase 0）

| 组件 | 依赖/要求 | 风险与结论 |
|---|---|---|
| 主工程 Gradle | AGP `9.1.0`、Kotlin `2.4.0`；`settings.gradle.kts` 需 `local.properties` 的 `flutter.sdk` | 无 Flutter SDK 时配置阶段直接失败；云构建需先装 Flutter |
| 主工程 Dart | `sdk: ^3.13.4`，Flutter `>=3.47.0`（lock） | CI 用 Flutter `3.47.7` |
| 主工程 CI 依赖 | Maven Central 返回 429 限流；已加阿里云镜像 init 脚本 | 保留镜像重定向；`plugins.gradle.org` 也要重定向 |
| PRoot | `libproot.so`、`libproot-loader.so`、`libtalloc.so`、`libandroid-shmem.so` | 已验证打包进 APK |
| Debian RootFS | `etc/os-release`、`var/lib/dpkg/status`、`usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1` | 静态检查通过；ELF64 LE e_machine=183 |
| XFCE/X11 | 客体需安装 `xfce4`、`x11` 相关包；Android 侧需 X11 Surface 库 | 依赖 CI NDK 构建；FluxLinux/MagicDesk 可借鉴 |
| Box64 | CMake>=3.19、ARM64 dynarec；Android 需 libandroid-sysv-semaphore/spawn | 设备上已实际编译 v0.4.5；注意 Android 上的 binfmt 需手动 |
| CrewAI | Python >=3.10,<3.14；pydantic/OpenAI/instructor/Qdrant/tokenizers/OpenTelemetry 等 | 客体 Python 3.12.15 可运行；依赖重，按需安装，缺失时用原生编排 |
| CAMEL | Python >=3.10,<3.15；numpy/faiss/onnxruntime 等 native 依赖 | 可选扩展，不在主路径强依赖 |
| MCP Python SDK | Python >=3.11；anyio/httpx2/pydantic/starlette/uvicorn | 客体 Python 3.12 满足；stdio 优先 |
| Aether | Kotlin/Compose、NDK 27.2.12479018、compileSdk 37 | 作为设计与代码参考，不整包引入（避免 NDK/SDK 冲突） |

## 已验证环境

- 主机工具：java 21、node v24.22.1、python 3.12.15、clang、git、tar；无 flutter/dart/gradle/adb。
- 设备客体：Ubuntu 24.04.5、Python 3.12.15、git 2.43.0、curl 8.5.0、apt 2.8.3、node 24.22.1、npm 11.19.1。
- 设备能力：uid=0 root（Shizuku）、SELinux Enforcing、`unshare -m` 成功（新 mount ns id）、`unshare -p/-U` 失败（Invalid argument）、chroot 可执行客体程序。
