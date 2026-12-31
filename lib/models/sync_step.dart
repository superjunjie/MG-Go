enum SyncStepState { pending, running, done, skipped, failed }

class SyncStep {
  const SyncStep({
    required this.id,
    required this.label,
    this.state = SyncStepState.pending,
    this.detail,
  });

  final String id;
  final String label;
  final SyncStepState state;
  final String? detail;

  bool get isFinished =>
      state == SyncStepState.done ||
      state == SyncStepState.skipped ||
      state == SyncStepState.failed;

  SyncStep copyWith({SyncStepState? state, String? detail}) => SyncStep(
        id: id,
        label: label,
        state: state ?? this.state,
        detail: detail ?? this.detail,
      );
}

/// 同步步骤的固定顺序（与 README 的只读链路一致）。
const List<(String, String)> kSyncStepDefinitions = <(String, String)>[
  ('vehicles', '车辆列表'),
  ('status', '实时车况'),
  ('energy_config', '能耗配置'),
  ('energy_accumulate', '累计数据'),
  ('energy_summary', '月度总览'),
  ('energy_trend', '能耗趋势'),
  ('energy_driving', '驾驶行为'),
  ('energy_charging', '充电行为'),
];

List<SyncStep> initialSyncSteps() => kSyncStepDefinitions
    .map((e) => SyncStep(id: e.$1, label: e.$2))
    .toList(growable: false);
