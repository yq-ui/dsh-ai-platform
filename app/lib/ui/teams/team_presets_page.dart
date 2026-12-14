import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../linux/linux_state.dart';
import '../agents/team_page.dart';

/// BOT 团队入口页：列出 8 个预设角色，并可进入既有团队协作页。
class TeamPresetsPage extends ConsumerStatefulWidget {
  const TeamPresetsPage({super.key});
  @override
  ConsumerState<TeamPresetsPage> createState() => _TeamPresetsPageState();
}

class _TeamPresetsPageState extends ConsumerState<TeamPresetsPage> {
  List<Map<String, String>>? _roles;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final roles = await ref.read(linuxBridgeProvider).teamPresets();
        if (mounted) setState(() => _roles = roles);
      } catch (e) {
        if (mounted) setState(() => _error = e.toString());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('BOT 团队')),
      body: _error != null
          ? Center(child: Text('错误：$_error'))
          : _roles == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: FilledButton(
                        onPressed: () => Navigator.of(context).push(
                          TeamPage.route(),
                        ),
                        child: const Text('打开团队协作'),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Text('预设角色'),
                    ),
                    for (final r in _roles!)
                      ListTile(
                        dense: true,
                        title: Text(r['name'] ?? ''),
                        subtitle: Text(r['id'] ?? ''),
                      ),
                  ],
                ),
    );
  }
}
