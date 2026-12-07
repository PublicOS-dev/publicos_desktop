import 'package:flutter/foundation.dart';
import 'package:publicos_core/publicos_core.dart';

/// What of a mature account shows, and when (twin of the client's
/// `utils/mature_accounts.dart`, without its iOS switch).
///
/// An account whose owner set `mature_content` ([Contact.isMatureContent]) is
/// hidden until the viewer accepts THAT account: the "are you 18+?" question
/// on its profile, kept per account in Core settings (`mature_ok.<address>`).
/// Hidden means its profile, banner, avatar and posts. Its comments and
/// reactions on other people's posts still show, with the avatar as initials.
const String kMatureOkPrefix = 'mature_ok.';

/// The accounts the signed-in viewer accepted, lowercase addresses.
final ValueNotifier<Set<String>> matureAccepted =
    ValueNotifier<Set<String>>(const <String>{});

/// Fires when what is hidden may have changed: an account was accepted or
/// removed.
final Listenable matureVisibility = matureAccepted;

String? _loadedFor;

/// Read the accepted set again (after a yes on a profile, or a removal in
/// Settings).
Future<void> reloadMatureAccepted() async {
  final set = <String>{};
  try {
    final all = await PublicOSSettings.getAllSettings();
    for (final e in all.entries) {
      if (e.key.startsWith(kMatureOkPrefix) && e.value.value == 'true') {
        set.add(e.key.substring(kMatureOkPrefix.length).toLowerCase());
      }
    }
  } catch (_) {} // signed out: nothing accepted
  matureAccepted.value = set;
}

/// True when [contact] is a mature account the viewer has not accepted, so
/// its posts and avatar must not paint. Never true for the viewer's own
/// account, or for a contact that is not marked mature. The accepted set is
/// read the first time this is asked for a signed-in account; until it
/// arrives every mature account counts as not accepted.
bool matureHidden(Contact? contact) {
  if (contact == null || !contact.isMatureContent) return false;
  final address = contact.publicosAddress?.eip55With0x.toLowerCase();
  if (address == null) return false;
  final me = PublicOS.myPublicosAddress?.toLowerCase();
  if (address == me) return false;
  if (me != null && _loadedFor != me) {
    _loadedFor = me;
    reloadMatureAccepted();
  }
  return !matureAccepted.value.contains(address);
}
