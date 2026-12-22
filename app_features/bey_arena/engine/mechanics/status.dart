import '../core/vec2.dart';
import '../sim/unit.dart';
import '../stats/stat_sheet.dart';
import 'keyword.dart';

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
    this.damagePerSecPerStack = 0,
    this.intangible = false,
    this.beforeHit,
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
  final double damagePerSecPerStack;

  /// Other beys pass through.
  final bool intangible;

  /// Changes a hit this bey takes part in, before damage is dealt.
  final void Function(HitContext h, BeyUnit self, StatusInstance s, BattleContext ctx)?
      beforeHit;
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
    // ── from abilities ──
    StatusDef(
      id: 'hardened',
      name: 'Hardened',
      isBuff: true,
      modify: (s, n) {
        s.mult(StatId.massGrams, 1.6);
        s.mult(StatId.damageTaken, 0.45);
        s.mult(StatId.burstChance, 0);
        s.mult(StatId.drive, 0.8);
      },
    ),
    StatusDef(
      id: 'bubbled',
      name: 'Bubbled',
      isBuff: true,
      beforeHit: (h, self, s, ctx) {
        if (!identical(h.defender, self)) return;
        h.damage = 0;
        h.defenderSpinLoss = 0;
        h.burstChanceMultiplier = 0;
        h.applyToDefender.clear();
        s.remaining = 0; // pop
        final d = h.attacker.pos - self.pos;
        final dir = d.length > 1e-6 ? d.normalized : const Vec2(1, 0);
        h.attacker.vel = h.attacker.vel + dir * 1100;
      },
    ),
    StatusDef(
      id: 'spiked',
      name: 'Spiked',
      isBuff: true,
      beforeHit: (h, self, s, ctx) {
        if (identical(h.defender, self)) h.recoil += h.damage * 0.45;
      },
    ),
    StatusDef(
      id: 'anchored',
      name: 'Anchored',
      isBuff: true,
      blocksDash: true,
      blocksDrive: true,
      modify: (s, n) {
        s.mult(StatId.massGrams, 3);
        s.mult(StatId.friction, 6);
        s.mult(StatId.damageTaken, 0.4);
      },
    ),
    const StatusDef(
      id: 'ghosted',
      name: 'Ghost',
      isBuff: true,
      intangible: true,
    ),
    StatusDef(
      id: 'giant',
      name: 'Giant',
      isBuff: true,
      modify: (s, n) {
        s.mult(StatId.radiusMm, 1.35);
        s.mult(StatId.massGrams, 1.5);
        s.mult(StatId.attack, 1.2);
        s.mult(StatId.damageTaken, 0.85);
      },
    ),
    StatusDef(
      id: 'shrunk',
      name: 'Shrunk',
      modify: (s, n) {
        s.mult(StatId.radiusMm, 0.68);
        s.mult(StatId.massGrams, 0.65);
        s.mult(StatId.attack, 0.75);
        s.mult(StatId.damageTaken, 1.15);
      },
    ),
    StatusDef(
      id: 'slipping',
      name: 'Slipping',
      blocksDash: true,
      modify: (s, n) {
        s.mult(StatId.friction, 0.15);
        s.mult(StatId.drive, 0.2);
      },
    ),
    StatusDef(
      id: 'burning',
      name: 'Burning',
      damagePerSecPerStack: 6,
      modify: (s, n) => s.mult(StatId.spinDrain, 1.25),
    ),
    StatusDef(
      id: 'stuck',
      name: 'Stuck',
      blocksDash: true,
      modify: (s, n) {
        s.mult(StatId.drive, 0.45);
        s.mult(StatId.friction, 2);
      },
    ),
    StatusDef(
      id: 'braced',
      name: 'Braced',
      isBuff: true,
      modify: (s, n) {
        s.mult(StatId.damageTaken, 0.55);
        s.mult(StatId.damageDealt, 1.3);
        s.mult(StatId.massGrams, 1.4);
      },
    ),
    StatusDef(
      id: 'charged',
      name: 'Charged',
      isBuff: true,
      modify: (s, n) => s.mult(StatId.damageDealt, 1.35),
    ),
  ];
}
