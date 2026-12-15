/// 私有自构版开关。CI 通过 `--dart-define=DSH_CUSTOM_BUILD=true` 打开：
/// 去掉首次启动的「认准官方下载渠道」页、「使用与隐私说明」弹层，设置里的
/// 「帮助与关于」分组（问 AI / 社区 / 诊断 / 关于）以及远程更新入口。
/// 普通构建与测试不传这个 define，保持默认 false，原有行为不变。
const bool kCustomBuild = bool.fromEnvironment('DSH_CUSTOM_BUILD', defaultValue: false);
