/// Seeded random numbers that give the same sequence on the VM and the web
/// (only 32-bit integer maths, safe under JavaScript numbers).
///
/// Algorithm: mulberry32.
class ArenaRng {
  ArenaRng(int seed) : _state = seed & 0xFFFFFFFF;

  int _state;

  int get state => _state;

  /// 32-bit multiply that never leaves the safe-integer range on the web.
  static int _imul(int a, int b) {
    final ah = (a >> 16) & 0xFFFF, al = a & 0xFFFF;
    final bh = (b >> 16) & 0xFFFF, bl = b & 0xFFFF;
    return ((al * bl) + ((((ah * bl) + (al * bh)) & 0xFFFF) << 16)) & 0xFFFFFFFF;
  }

  /// Next unsigned 32-bit integer.
  int nextUint32() {
    _state = (_state + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _state;
    t = _imul(t ^ (t >> 15), t | 1);
    t ^= (t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF;
    return (t ^ (t >> 14)) & 0xFFFFFFFF;
  }

  /// In [0, 1).
  double nextDouble() => nextUint32() / 4294967296.0;

  /// In [min, max).
  double range(double min, double max) => min + (max - min) * nextDouble();

  /// In [0, max).
  int nextInt(int max) => max <= 0 ? 0 : (nextDouble() * max).floor();

  bool chance(double p) => p > 0 && nextDouble() < p;

  /// A child generator, so adding a roll in one system doesn't shift another.
  ArenaRng fork(int salt) => ArenaRng(nextUint32() ^ (salt * 0x9E3779B1 & 0xFFFFFFFF));
}
