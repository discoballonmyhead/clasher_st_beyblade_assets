import '../stats/stat_sheet.dart';

// =============================================================================
// STATUSES
// Timed buffs and debuffs. Registered by id like keywords; keywords put them
// on beys through BattleContext.applyStatus.
// =============================================================================

enum StackMode {
  /// A new application resets the time; stacks stay 1.
  refresh,

  /// Adds a stack (up to maxStacks) and resets the time.
  stack,

  /// Keeps the longer of the two times.
  longest,
}

class StatusDef {
  const StatusDef({
    required this.id,
    required this.name,
    this.isBuff = false,
    this.stackMode = StackMode.refresh,
    this.maxStacks = 1,
    this.blocksActives = false,
    this.blocksDash = false,
    this.blocksDrive = false,
    this.modify,
    this.regenPerSecPerStack = 0,
  });

  final String id;
  final String name;
  final bool isBuff;
  final StackMode stackMode;
  final int maxStacks;
  final bool blocksActives;
  final bool blocksDash;
  final bool blocksDrive;

  /// Stat changes per tick, given the current stacks.
  final void Function(StatSink sink, int stacks)? modify;
  final double regenPerSecPerStack;
}

class StatusInstance {
  StatusInstance(this.def, this.remaining, {this.stacks = 1, this.sourceUid});

  final StatusDef def;
  double remaining;
  int stacks;
  final int? sourceUid;
}

class StatusRegistry {
  StatusRegistry._() {
    for (final d in _builtins) {
      register(d);
    }
  }
  static final StatusRegistry instance = StatusRegistry._();

  final Map<String, StatusDef> _defs = {};

  void register(StatusDef d) => _defs[d.id] = d;
  StatusDef? operator [](String id) => _defs[id];
  Iterable<StatusDef> get all => _defs.values;

  static final List<StatusDef> _builtins = [
    StatusDef(
      id: 'stunned',
      name: 'Stunned',
      blocksActives: true,
      blocksDash: true,
      blocksDrive: true,
      modify: (s, n) => s.mult(StatId.friction, 2.5),
    ),
    StatusDef(
      id: 'slowed',
      name: 'Slowed',
      stackMode: StackMode.stack,
      maxStacks: 3,
      modify: (s, n) => s.mult(StatId.drive, 1 - 0.2 * n),
    ),
    StatusDef(
      id: 'hasted',
      name: 'Hasted',
      isBuff: true,
      modify: (s, n) => s.mult(StatId.drive, 1.5),
    ),
    const StatusDef(
      id: 'silenced',
      name: 'Silenced',
      blocksActives: true,
      blocksDash: true,
    ),
    const StatusDef(
      id: 'regen',
      name: 'Regen',
      isBuff: true,
      stackMode: StackMode.stack,
      maxStacks: 5,
      regenPerSecPerStack: 12,
    ),
    StatusDef(
      id: 'shielded',
      name: 'Shielded',
      isBuff: true,
      modify: (s, n) => s.add(StatId.guard, 0.25),
    ),
    StatusDef(
      id: 'destabilized',
      name: 'Destabilized',
      stackMode: StackMode.stack,
      maxStacks: 3,
      modify: (s, n) {
        s.mult(StatId.spinDrain, 1 + 0.25 * n);
        s.mult(StatId.friction, 1 + 0.15 * n);
      },
    ),
  ];
}
