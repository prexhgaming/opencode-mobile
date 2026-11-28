import 'dart:math';

/// OpenCode-compatible identifiers, ported from zyn-api's
/// `adapters/opencode-zen.js`.
///
/// These are bit-exact rather than merely similar because the free tier gates on
/// the *shape* of the ids: `ses_` / `msg_` followed by 12 lowercase hex chars
/// decoded from the timestamp, then 14 base62 chars of entropy. Upstream reads
/// that embedded timestamp and refuses sessions older than roughly 30 days, so a
/// long-lived process re-mints its session weekly — comfortably inside the
/// window — and keeps prompt-cache affinity the rest of the time.
library;

const String _base62 =
    '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';

final Random _random = Random.secure();

/// Low 48 bits — the id only carries 12 hex chars.
const int _idMask = 0xFFFFFFFFFFFF;

final RegExp opencodeSessionRe = RegExp(r'^ses_[0-9a-f]{12}[0-9A-Za-z]{14}$');
final RegExp opencodeRequestRe = RegExp(r'^msg_[0-9a-f]{12}[0-9A-Za-z]{14}$');

/// Random lowercase hex, used for the project id and trace ids.
String randomHex(int bytes) {
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < bytes; i++) {
    buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

String _randomBase62(int length) {
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < length; i++) {
    buffer.write(_base62[_random.nextInt(_base62.length)]);
  }
  return buffer.toString();
}

/// 48-bit big-endian hex, the encoding upstream decodes back into a timestamp.
String _timeHex(int value) {
  final int masked = value & _idMask;
  final StringBuffer buffer = StringBuffer();
  for (int shift = 40; shift >= 0; shift -= 8) {
    buffer.write(((masked >> shift) & 0xFF).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

int _lastSessionTs = 0;
int _sessionCounter = 0;

/// `ses_…` — the session id upstream meters and caches against.
///
/// The counter disambiguates ids minted inside the same millisecond, and the
/// timestamp is inverted so consecutive sessions do not sort monotonically.
String generateSessionId({int? timestamp}) {
  final int ts = timestamp ?? DateTime.now().millisecondsSinceEpoch;
  if (ts != _lastSessionTs) {
    _lastSessionTs = ts;
    _sessionCounter = 0;
  }
  _sessionCounter++;
  final int current = ts * 0x1000 + _sessionCounter;
  return 'ses_${_timeHex(~current)}${_randomBase62(14)}';
}

/// `msg_…` — the per-request id. Its timestamp is *not* inverted.
String generateRequestId({int? timestamp}) {
  final int ts = timestamp ?? DateTime.now().millisecondsSinceEpoch;
  final int current = ts * 0x1000 + 1;
  return 'msg_${_timeHex(current)}${_randomBase62(14)}';
}

/// Seven days: short enough to stay inside upstream's ~30-day session window.
const Duration sessionMaxAge = Duration(days: 7);

/// Bounds memory when many keys are in play.
const int maxCallerSessions = 128;

class _CallerSession {
  _CallerSession(this.id, this.mintedAt);

  final String id;
  final DateTime mintedAt;
}

/// Per-caller sessions, in least-recently-used order.
///
/// One shared session meant a single caller's quota 429 re-minted the session
/// out from under every other concurrent caller, so each key gets its own.
final Map<String, _CallerSession> _callerSessions = <String, _CallerSession>{};

String? _sharedSession;
DateTime? _sharedMintedAt;

String _mint() {
  final String fresh = generateSessionId();
  if (!opencodeSessionRe.hasMatch(fresh)) {
    // Never hand upstream an id it will reject: a shape failure is a bug here.
    throw StateError('generated session id failed the shape check: $fresh');
  }
  return fresh;
}

/// Session id for one request; `null` (or empty) uses the process-wide one.
String currentSession(String? callerKey) {
  if (callerKey != null && callerKey.isNotEmpty) {
    final _CallerSession? existing = _callerSessions[callerKey];
    final DateTime now = DateTime.now();
    if (existing != null && now.difference(existing.mintedAt) <= sessionMaxAge) {
      // Re-insert to refresh the LRU position.
      _callerSessions
        ..remove(callerKey)
        ..[callerKey] = existing;
      return existing.id;
    }
    return _storeCallerSession(callerKey, _mint());
  }

  final DateTime now = DateTime.now();
  final DateTime? mintedAt = _sharedMintedAt;
  if (_sharedSession == null ||
      mintedAt == null ||
      now.difference(mintedAt) > sessionMaxAge) {
    _sharedSession = _mint();
    _sharedMintedAt = now;
  }
  return _sharedSession!;
}

String _storeCallerSession(String callerKey, String id) {
  _callerSessions
    ..remove(callerKey)
    ..[callerKey] = _CallerSession(id, DateTime.now());
  while (_callerSessions.length > maxCallerSessions) {
    _callerSessions.remove(_callerSessions.keys.first);
  }
  return id;
}

/// Re-mint after a quota 429 — only for the caller that actually hit it.
String burnSession(String? callerKey) {
  if (callerKey != null && callerKey.isNotEmpty) {
    return _storeCallerSession(callerKey, _mint());
  }
  _sharedSession = _mint();
  _sharedMintedAt = DateTime.now();
  return _sharedSession!;
}

/// Test hook: forget every session.
void resetSessionsForTest() {
  _callerSessions.clear();
  _sharedSession = null;
  _sharedMintedAt = null;
  _lastSessionTs = 0;
  _sessionCounter = 0;
}
