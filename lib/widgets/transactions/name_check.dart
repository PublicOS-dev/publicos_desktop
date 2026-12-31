import 'dart:async';

import 'package:publicos_core/publicos_core.dart';

/// What the chain says about the name a saved contact is shown under.
enum NameCheckState { checking, confirmed, changed, unanswered }

class NameCheck {
  const NameCheck(this.state, [this.nameNow]);

  final NameCheckState state;

  /// The account's name on chain, set when [state] is `changed`. Null there
  /// means the account has no name any more.
  final String? nameNow;
}

/// Checks saved contacts against the chain while the send sheet shows them.
/// A name can change hands, and a saved contact keeps the old one, so a row
/// found by name is not trusted until the chain has given the account's name.
///
/// One per open sheet. An answer is kept until the sheet closes; a read that
/// failed is asked again on the next [check]. Nothing is saved.
class ContactNameChecks {
  ContactNameChecks(this.onChanged, {Future<String?> Function(EthereumAddress)? read})
      : _read = read ?? PublicOSContacts.readDisplayNameOrThrow;

  final void Function() onChanged;
  final Future<String?> Function(EthereumAddress) _read;
  final Map<String, NameCheck> _checks = {};
  final Map<String, Future<NameCheck>> _running = {};
  bool _disposed = false;

  static String _key(Contact c) => c.publicosAddress!.eip55With0x.toLowerCase();

  /// The last known answer, null when this contact was never asked about.
  NameCheck? of(Contact c) => c.publicosAddress == null ? null : _checks[_key(c)];

  Future<NameCheck> check(Contact c) {
    final key = _key(c);
    final known = _checks[key];
    if (known != null &&
        (known.state == NameCheckState.confirmed ||
            known.state == NameCheckState.changed)) {
      return Future.value(known);
    }
    return _running[key] ??= _ask(c, key);
  }

  Future<NameCheck> _ask(Contact c, String key) async {
    _checks[key] = const NameCheck(NameCheckState.checking);
    NameCheck answer;
    try {
      final now = await _read(c.publicosAddress!);
      final saved = c.displayName; // the name the row shows
      final same = now == null
          ? saved.toLowerCase() == key
          : saved.toLowerCase() == now.toLowerCase();
      answer = same
          ? const NameCheck(NameCheckState.confirmed)
          : NameCheck(NameCheckState.changed, now);
    } catch (_) {
      answer = const NameCheck(NameCheckState.unanswered);
    }
    _checks[key] = answer;
    _running.remove(key);
    if (!_disposed) onChanged();
    return answer;
  }

  void dispose() => _disposed = true;
}
