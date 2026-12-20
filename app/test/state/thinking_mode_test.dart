import 'package:dsh_app/state/thinking_mode_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

ModelInfo _model(List<String> efforts) => ModelInfo(
  provider: 'deepseek-official',
  id: 'deepseek-v4',
  name: 'V4',
  efforts: [for (final id in efforts) ReasoningEffort(id, id, null)],
);

void main() {
  test('maps the master level to the closest offered effort', () {
    final deepseek = _model(['off', 'low', 'high', 'max']);
    expect(resolveThinkingEffort(ThinkingLevel.low, deepseek), 'low');
    expect(resolveThinkingEffort(ThinkingLevel.medium, deepseek), 'high');
    expect(resolveThinkingEffort(ThinkingLevel.high, deepseek), 'high');
    expect(resolveThinkingEffort(ThinkingLevel.xhigh, deepseek), 'max');
    expect(resolveThinkingEffort(ThinkingLevel.max, deepseek), 'max');
    expect(resolveThinkingEffort(ThinkingLevel.max, _model([])), isNull);
    expect(applyThinkingMode(const ModelSelection(provider: 'p', model: 'm', reasoningEffort: 'low'), _model(['low', 'high']), const ThinkingMode(enabled: false, level: ThinkingLevel.max)).reasoningEffort, 'low');
    expect(applyThinkingMode(const ModelSelection(provider: 'p', model: 'm', reasoningEffort: 'low'), _model(['low', 'high']), const ThinkingMode(enabled: true, level: ThinkingLevel.max)).reasoningEffort, 'high');
  });

  test('thinking mode storage round-trips and falls back on bad input', () {
    const mode = ThinkingMode(enabled: true, level: ThinkingLevel.xhigh);
    expect(ThinkingMode.fromStorage(mode.toStorage()), mode);
    expect(ThinkingMode.fromStorage('garbage'), const ThinkingMode());
    expect(const ThinkingMode().enabled, isFalse);
  });
}
