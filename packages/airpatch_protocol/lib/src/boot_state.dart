/// Which patch to load, as an immutable state machine.
class BootState {
  const BootState({
    this.good,
    this.pending,
    this.trial,
    this.highest = 0,
    this.bad = const [],
  });

  factory BootState.fromJson(Map<String, dynamic> json) => BootState(
    good: json['good'] as int?,
    pending: json['pending'] as int?,
    trial: json['trial'] as int?,
    highest: json['highest'] as int? ?? 0,
    bad: List<int>.unmodifiable(json['bad'] as List? ?? const []),
  );

  /// Last patch that started successfully.
  final int? good;

  /// Downloaded, waiting for the next launch.
  final int? pending;

  /// Loaded but not yet confirmed.
  final int? trial;

  /// Highest patch number ever staged, to block downgrades.
  final int highest;

  /// Patches that failed to start.
  final List<int> bad;

  /// The patch to load now, or null for the shipped app.
  int? get current => trial ?? good;

  bool get onTrial => trial != null;

  BootState stage(int number) => BootState(
    good: good,
    pending: number,
    trial: trial,
    highest: number > highest ? number : highest,
    bad: bad,
  );

  /// Call once per process start, and persist before loading anything.
  BootState launch() {
    final failed = List<int>.unmodifiable([...bad, ?trial]);
    final next = pending != null && !failed.contains(pending) ? pending : null;
    return BootState(good: good, trial: next, highest: highest, bad: failed);
  }

  BootState succeed() => trial == null
      ? this
      : BootState(good: trial, pending: pending, highest: highest, bad: bad);

  Map<String, Object?> toJson() => {
    'good': good,
    'pending': pending,
    'trial': trial,
    'highest': highest,
    'bad': bad,
  };
}
