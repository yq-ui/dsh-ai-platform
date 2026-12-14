import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../linux/linux_state.dart';

/// MCP 工具中心：展示平台注册表里的工具（数据来自 Kotlin PlatformToolCatalog）。
class McpToolsPage extends ConsumerStatefulWidget {
  const McpToolsPage({super.key});
  @override
  ConsumerState<McpToolsPage> createState() => _McpToolsPageState();
}

class _McpToolsPageState extends ConsumerState<McpToolsPage> {
  List<Map<String, String>>? _tools;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final tools = await ref.read(linuxBridgeProvider).platformTools();
        if (mounted) setState(() => _tools = tools);
      } catch (e) {
        if (mounted) setState(() => _error = e.toString());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MCP 工具中心')),
      body: _error != null
          ? Center(child: Text('错误：$_error'))
          : _tools == null
              ? const Center(child: CircularProgressIndicator())
              : ListView.separated(
                  itemCount: _tools!.length,
                  separatorBuilder: (context, index) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final t = _tools![i];
                    return ListTile(title: Text(t['id'] ?? ''), subtitle: Text(t['name'] ?? ''));
                  },
                ),
    );
  }
}
