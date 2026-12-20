import 'package:dsh_app/state/context_saver_state.dart';
import 'package:dsh_app/state/usage_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compacts an idle session once it reaches the threshold', () {
    const saver = ContextSaver(autoCompact: true, thresholdPercent: 70);
    const usage = SessionUsage(projectedTokens: 7000, contextWindow: 10000);
    expect(shouldAutoCompact(saver, usage, running: false), isTrue);
    expect(shouldAutoCompact(saver, usage, running: true), isFalse);
    expect(shouldAutoCompact(saver, const SessionUsage(projectedTokens: 6000, contextWindow: 10000), running: false), isFalse);
    expect(shouldAutoCompact(const ContextSaver(autoCompact: false), usage, running: false), isFalse);
    expect(shouldAutoCompact(saver, const SessionUsage(), running: false), isFalse);
  });

  test('growth guard needs 8% of the window after a compaction, at least 1024 tokens', () {
    expect(autoCompactGrowth(100000), 8000);
    expect(autoCompactGrowth(8000), 1024);
  });

  test('context saver storage round-trips and clamps the threshold', () {
    const saver = ContextSaver(autoCompact: false, thresholdPercent: 60);
    expect(ContextSaver.fromStorage(saver.toStorage()), saver);
    expect(ContextSaver.fromStorage('true;95').thresholdPercent, 90);
    expect(ContextSaver.fromStorage('true;1').thresholdPercent, 50);
    expect(ContextSaver.fromStorage('nonsense'), const ContextSaver());
  });
}
