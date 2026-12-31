import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/org_management/vote_action_name.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_core/publicos_core.dart';

void main() {
  VoteHistoryItem vote(VoteActionType type, [Map<String, dynamic> parameters = const {}]) => VoteHistoryItem(
        id: '1',
        orgAddress: '',
        actionType: type,
        initiator: '',
        startTime: DateTime(2026),
        status: VoteStatus.executed,
        yesVotes: 1,
        requiredThreshold: 1,
        voters: const [],
        parameters: parameters,
      );
  final en = lookupAppLocalizations(const Locale('en'));
  final es = lookupAppLocalizations(const Locale('es'));

  test("in English every vote keeps Core's name", () {
    for (final type in VoteActionType.values) {
      expect(voteActionName(en, vote(type)), vote(type).actionDisplayName, reason: type.name);
    }
    for (final type in [VoteActionType.setRecord, VoteActionType.deleteRecord]) {
      final v = vote(type, {'keyParam': 'profile.cover_image'});
      expect(voteActionName(en, v), v.actionDisplayName);
    }
  });

  test('in Spanish every vote has its own name, none left in English', () {
    final names = [for (final type in VoteActionType.values) voteActionName(es, vote(type))];
    expect(names.toSet().length, names.length);
    for (final type in VoteActionType.values) {
      expect(voteActionName(es, vote(type)), isNot(vote(type).actionDisplayName), reason: type.name);
    }
    expect(voteActionName(es, vote(VoteActionType.setRecord, {'keyParam': 'avatar'})), 'Definir Avatar');
  });
}
