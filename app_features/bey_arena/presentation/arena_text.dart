import '../engine/mechanics/keyword.dart';
import '../engine/mechanics/status.dart';
import '../engine/sim/events.dart';
import '../progression/progression_rules.dart';

/// Every word the arena shows, in one place so a host app can translate it
/// (replace [ArenaText.current] with its own subclass).
class ArenaText {
  const ArenaText();

  static ArenaText current = const ArenaText();

  String get title => 'Bey Arena';
  String get simulator => 'Simulator';
  String get simulatorSub =>
      'Pick beys and a stadium, then watch, step or skip.';
  String get quickBattle => 'Quick battle';
  String get quickBattleSub =>
      'Your team against a random one. You control the X-Dash.';
  String get yourTeam => 'Your team';
  String get yourTeamSub => 'Up to 3 beys. They fight one at a time.';
  String get sideA => 'Side A';
  String get sideB => 'Side B';
  String get you => 'You';
  String get opponent => 'Opponent';
  String get addBey => 'Add bey';
  String get pickBey => 'Pick a bey';
  String get blade => 'Blade';
  String get ratchet => 'Ratchet';
  String get bit => 'Bit';
  String get pickRatchet => 'Pick a ratchet';
  String get needsRatchet => 'Needs a ratchet';

  /// The ratchet is part of [part] (a blade like Bullet Griffon or a bit like
  /// Turbo), so the bey has no separate ratchet.
  String builtInto(String part) => 'Built into $part';
  String get mode => 'Mode';
  String get presets => 'Saved and stock combos';
  String get search => 'Search';
  String get done => 'Done';
  String get cancel => 'Cancel';
  String get stadium => 'Stadium';
  String get seed => 'Seed';
  String get ai => 'AI';
  String get start => 'Start';
  String get restart => 'Restart';
  String get play => 'Play';
  String get pause => 'Pause';
  String get step => 'Step';
  String get plusSecond => '+1 s';
  String get skipToEnd => 'Skip to end';
  String get speed => 'Speed';
  String get log => 'Log';
  String get stats => 'Stats';
  String get launch => 'LAUNCH';

  // v4.3: shop, stages
  String get bladesTab => 'Blades';
  String get exchange => 'Exchange';
  String exchangeOffer(int amount, String what, int price, String mc) =>
      '+$amount $what - $price $mc';
  String get stages => 'Stages';
  String get stagesSub => 'Roguelike runs: minion hordes, bosses and rivals.';
  String stageWave(int wave, int of) => 'Wave $wave/$of';
  String enemiesLeft(int n) => '$n left';
  String get stageCleared => 'Stage cleared!';
  String get stageFailed => 'Stage failed';
  String stageClears(int n) => n == 0 ? 'Not cleared' : 'Cleared ×$n';
  String get stageLocked => 'Clear the previous stage first';
  String get stageStart => 'Start';
  String get firstClearBonus => 'First clear';
  String get boss => 'Boss';
  String get megaBoss => 'Mega boss';
  String get rival => 'Rival';
  String get minions => 'Minions';
  String get skillPoints => 'Skill points';
  String get needTeam => 'Pick your team first';
  // v5: modes, time slow, auras
  String get modeSimulation => 'Classic';
  String get modeGame => 'Time slow';
  String get modeLabel => 'Battle style';
  String get modeGameHint =>
      'X-Dash slows time: draw your path and fire auras.';
  String get timeSlow => 'TIME SLOW';
  String get drawPath => 'Draw your path';
  String get gauge => 'Gauge';
  String get auras => 'Auras';
  String get aurasSub => 'Buffs and debuffs for the game mode. Carry up to 3.';
  String get carried => 'Carried';
  String get carry => 'Carry';
  String get unlockAura => 'Unlock';
  String get levelUp => 'Level up';
  String get maxed => 'Maxed';
  String auraLevelText(int lv) => 'Lv $lv';
  String auraName(String id) => id
      .split('_')
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
      .join(' - ');
  String get carryLimit => 'Carry up to 3 auras.';
  String get noStages =>
      'No stages yet. Add assets/bey_arena/config/stages.json.';
  String get xDash => 'X-DASH';
  String get leave => 'Leave';
  String get again => 'Again';
  String get youWin => 'You win!';
  String get youLose => 'You lose';
  String get draw => 'Draw';
  String get loading => 'Loading…';
  String get noParts => 'No parts yet. Sync the parts catalog first.';
  String get needBeys => 'Each side needs at least one bey.';
  String get battleMissing =>
      'This battle has no teams. Start it from the arena.';
  String get backToArena => 'Back to the arena';
  String get filledFromDefaults => 'Filled from defaults';
  String get keywords => 'Mechanics';
  String get hp => 'HP';
  String get spin => 'Spin';
  String round(int n) => 'Round $n';

  // Launch minigame.
  String get launchPickDrop => 'Tap where to drop your bey';
  String launchNext(String bey) => 'Next up: $bey';
  String get launchReady => 'Ready';
  String get launchTooClose => 'Too close to the other bey';
  String get launchOffStadium => 'Drop it on the stadium';
  String get launchGo => 'GO SHOOT!';
  String get launchSwipeHint => 'Swipe across fast';
  String get launchTooEarly => 'Wait for GO!';
  String launchRpm(int rpm) => '${_thousands(rpm)} RPM';
  String launchRating(double share) => share >= 0.95
      ? 'Max launch!'
      : share >= 0.75
          ? 'Great launch'
          : share >= 0.45
              ? 'Good launch'
              : 'Weak launch';
  String get launchRpmLabel => 'Launch RPM';
  String get launchFull => 'Full';
  String get launchSwipeToSet => 'Swipe to set';
  String get launchTimeout => 'Too slow: a weak launch';

  static String _thousands(int n) {
    final s = n.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  // ── progression ──────────────────────────────────────────────────────
  String get battle => 'Battle';
  String get battleSub =>
      'Your team against a CPU team near your level. Earn XP and MC.';
  String get roster => 'Your beys';
  String get rosterSub => 'Levels, mastery, parts and skills.';
  String get shop => 'Shop';
  String get shopSub => 'Blades, ratchets and bits for MC, tokens or gems.';
  String get summon => 'Summon';
  String get summonSub => 'Spirits for new beys, mastery and XP.';
  String get freeTeam => 'Free team';
  String get freeTeamSub => 'Any parts, no rewards. For testing combos.';
  String get team => 'Team';
  String get teamEmpty => 'No beys in your team. Add some from Your beys.';
  String get inTeam => 'In team';
  String get addToTeam => 'Add to team';
  String get removeFromTeam => 'Remove from team';
  String get teamFull => 'A team has up to 3 beys.';
  String get locked => 'Locked';
  String get owned => 'Owned';
  String get unlock => 'Unlock';
  String get mastery => 'Mastery';
  String get raiseMastery => 'Raise mastery';
  String get masteryMaxed => 'Mastery is maxed';
  String get feed => 'Feed spirits';
  String get skills => 'Skills';
  String get noSkills => 'This bey has no skill tree yet.';
  String get parts => 'Parts';
  String get ratchets => 'Ratchets';
  String get bits => 'Bits';
  String get buy => 'Buy';
  String get pity => 'Pity';
  String get summonOne => 'Summon ×1';
  String get summonTen => 'Summon ×10';
  String get youGot => 'You got';
  String get ok => 'OK';
  String get rename => 'Rename';
  String get name => 'Name';
  String get save => 'Save';
  String get reset => 'Start over';
  String get resetAsk =>
      'This deletes your game progress on this device. Continue?';
  String get testMode => 'Test mode: progress stays on this device.';
  String get maxLevel => 'Max level';
  String get noBit => 'Pick a bit to battle with this bey.';
  String get missingParts => 'Some beys in your team are missing parts.';
  String get loadFailed => 'Could not load the game.';
  String get retry => 'Retry';
  String get pay => 'Pay';
  String level(int n) => 'Level $n';
  String beyLevel(int n) => 'Lv $n';
  String masteryN(int n) => 'Mastery $n';
  String xpOf(int into, int need) => '$into / $need XP';
  String spirits(int n) => '$n spirits';
  String needSpirits(int have, int need) => '$have / $need spirits';
  String unlocksAt(int level) => 'Level $level';
  String pityLeft(int left) => 'Epic within $left';
  String record(int w, int l) => '$w W - $l L';

  /// One line for a reward list.
  String grant(Grant g,
          {required String Function(String id) part,
          required String Function(String id) currencyName}) =>
      switch (g) {
        XpGrant(:final amount, :final bladeId) =>
          bladeId == null ? '+$amount XP' : '${part(bladeId)}: +$amount XP',
        LevelUpGrant(:final level, :final bladeId, :final bracket) => bladeId ==
                null
            ? 'Level $level!${bracket == null ? '' : ' You are now $bracket.'}'
            : '${part(bladeId)} reached level $level',
        CurrencyGrant(:final currency, :final amount) =>
          '+$amount ${currencyName(currency)}',
        BladeUnlockedGrant(:final bladeId) => 'New bey: ${part(bladeId)}',
        SpiritsGrant(:final bladeId, :final amount, :final rarity) =>
          '${this.rarity(rarity.name)}: ${part(bladeId)} ×$amount ${amount == 1 ? 'spirit' : 'spirits'}',
        PartGrant(:final partId) => 'Got ${part(partId)}',
        MasteryGrant(:final bladeId, :final mastery) =>
          '${part(bladeId)}: mastery $mastery',
        NodeGrant(:final bladeId) => '${part(bladeId)}: new skill',
      };

  String rarity(String r) => switch (r) {
        'common' => 'Common',
        'rare' => 'Rare',
        'epic' => 'Epic',
        _ => r,
      };
  String sideWins(int side) => side == 0 ? 'Side A wins' : 'Side B wins';

  String finish(KoReason r) => switch (r) {
        KoReason.burst => 'Burst',
        KoReason.spin => 'Spin',
        KoReason.over => 'Over',
        KoReason.xtreme => 'Xtreme',
        KoReason.time => 'Time',
      };

  /// One line for the event log, or null for events the log skips.
  String? describe(ArenaEvent e) {
    String t(double s) => s.toStringAsFixed(1);
    return switch (e) {
      RoundStarted(:final round, :final units) =>
        '${this.round(round)}: ${units.where((u) => u.side == 0).map((u) => u.name).join(', ')} vs '
            '${units.where((u) => u.side == 1).map((u) => u.name).join(', ')}',
      HitEvent(
        :final attacker,
        :final defender,
        :final damage,
        :final pierce,
        :final xtreme
      ) =>
        '${t(e.time)}  ${attacker.name} hits ${defender.name} for ${damage.round()}'
            '${pierce ? ' - pierce' : ''}${xtreme ? ' - Xtreme' : ''}',
      KnockedOut(:final unit, :final reason) =>
        '${t(e.time)}  ${unit.name}: ${finish(reason)} finish',
      AbilityCast(:final unit, :final keywordId) =>
        '${t(e.time)}  ${unit.name} uses ${keywordLabel(keywordId)}',
      KeywordTriggered(:final unit, :final keywordId, :final detail) =>
        '${t(e.time)}  ${unit.name}: ${keywordLabel(keywordId)}${detail == null ? '' : ' ($detail)'}',
      StatusApplied(:final unit, :final statusId) =>
        '${t(e.time)}  ${unit.name}: ${statusLabel(statusId)}',
      XtremeGrab(:final unit, :final fromDash) =>
        '${t(e.time)}  ${unit.name} rides the Xtreme line${fromDash ? ' (X-Dash)' : ''}',
      XDashUsed(:final unit) => '${t(e.time)}  ${unit.name} X-Dash!',
      PocketSaved(:final unit) =>
        '${t(e.time)}  ${unit.name} bounces out of a pocket',
      UnitSplit(:final parent, :final children) =>
        '${t(e.time)}  ${parent.name} splits into ${children.length}',
      RoundEnded(:final winnerSide) => winnerSide == null
          ? '${t(e.time)}  Double knock-out'
          : '${t(e.time)}  ${sideWins(winnerSide)} the round',
      MatchEnded(:final winnerSide) =>
        winnerSide == null ? 'Match: draw' : 'Match: ${sideWins(winnerSide)}',
      TimeSlowStarted(:final side) =>
        '${t(e.time)}  ${side == 0 ? you : opponent}: time slow!',
      TimeSlowEnded() => null,
      AuraFired(:final side, :final auraId) =>
        '${t(e.time)}  ${side == 0 ? you : opponent} fires ${auraName(auraId)}',
      // Minions of a horde join by the hundred: the log skips them.
      UnitSpawned(:final unit) => unit.build.role == 'minion'
          ? null
          : '${t(e.time)}  ${unit.name} joins the battle',
      WallHit() => null,
    };
  }

  String keywordLabel(String id) => switch (id) {
        'dynamic_stat' => 'gimmick shift',
        'dual_mode' => 'mode',
        'split' => 'split',
        'low_profile' => 'low profile',
        'burst_guard' => 'burst guard',
        'burst_breaker' => 'burst breaker',
        'regen' => 'regen',
        'aura' => 'aura',
        _ => KeywordRegistry.instance.nameOf(id) ?? id.replaceAll('_', ' '),
      };

  /// What an ability or mechanic does, or '' when nobody wrote it.
  String keywordHelp(String id) => KeywordRegistry.instance.describe(id);

  String statusLabel(String id) => StatusRegistry.instance[id]?.name ?? id;

  String get stadiumRandom => 'Surprise me';
  String get stadiumRandomHint => 'A different stadium every battle.';
  String get howToPlay => 'How to play';
  List<(String, String)> get rules => const [
        (
          'The platform',
          'The floor slants down to a concave middle from every side, so beys '
              'always fall back in. Each stadium has its own shape.'
        ),
        (
          'The rail',
          'It lies on top of the platform. A fast bey can catch it and dash '
              'along it; where the rail bends in, the bey is thrown at the '
              'middle and its hit counts far more.'
        ),
        (
          'The boundary and the pockets',
          'Walls close the platform, except where a pocket is attached. '
              'Knock the other bey into one.'
        ),
        (
          'Launch',
          'Tap where to drop your bey, then swipe on GO. A faster swipe is a '
              'faster launch.'
        ),
        (
          'X-Dash',
          'The ring fills up over time and with every hit. Press it (or the '
              'space bar) to dash for the rail. In the Time slow style it '
              'slows time instead: draw your path and fire auras.'
        ),
      ];
  String get finishesTitle => 'Ways to win a round';
  String finishHelp(KoReason r) => switch (r) {
        KoReason.burst => 'The other bey comes apart: out of HP, or a hard hit below the yellow mark.',
        KoReason.spin => 'It stops spinning before yours.',
        KoReason.over => 'It falls into an Over pocket.',
        KoReason.xtreme => 'It falls into the Xtreme pocket.',
        KoReason.time => 'Time is up.',
      };
  String roundLine(int round, bool won, KoReason? r) =>
      '${this.round(round)}: ${won ? you : opponent}${r == null ? '' : ' - ${finish(r)}'}';
  String get odds => 'Odds';
  String get setup => 'Setup';
  String oddsRun(int n) => 'Play $n matches';
  String get oddsStop => 'Stop';
  String get oddsHint =>
      'Plays the match again and again with new luck and counts who wins.';
  String oddsDone(int done, int of) => '$done of $of matches';
  String oddsRound(double s) => 'A round lasts ${s.toStringAsFixed(1)} s on average.';
  String wins(int percent) => '$percent% wins';
  String get abilities => 'Abilities';
  String get abilitiesOn => 'Whacky abilities';
  String get abilitiesHint => 'Off: parts and physics only.';
  String get noAbilities => 'No abilities on these parts.';
}
