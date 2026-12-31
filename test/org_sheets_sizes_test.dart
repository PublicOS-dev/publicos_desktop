import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/org_management/cancel_vote_sheet.dart';
import 'package:publicos_desktop/widgets/org_management/children_sheet.dart';
import 'package:publicos_desktop/widgets/org_management/delegate_vote_sheet.dart';
import 'package:publicos_desktop/widgets/org_management/history_sheet.dart';
import 'package:publicos_desktop/widgets/org_management/members_sheet.dart';
import 'package:publicos_desktop/widgets/org_management/start_new_vote_sheet.dart';
import 'package:publicos_desktop/widgets/org_management/voters_sheet.dart';
import 'package:publicos_desktop/widgets/profile/manage_profile_tabs_sheet.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An organization's sheets, filled, at large text on narrow phones, in both
/// languages: nothing overflows. Nothing here reaches the network.
/// `--dart-define=SHOTS=<folder>` also saves a picture of each.
const _shots = String.fromEnvironment('SHOTS');

Widget _opens(void Function(BuildContext) open) => Builder(
    builder: (context) =>
        Scaffold(body: Center(child: TextButton(onPressed: () => open(context), child: const Text('open')))));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
  });

  setUpAll(() async {
    // the real letters: the test font is twice as wide
    final bytes = File('assets/fonts/SpaceGrotesk-SemiBold.ttf').readAsBytesSync();
    for (final family in ['SpaceGrotesk', 'Roboto', 'monospace']) {
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  EthereumAddress addr(int i) => EthereumAddress.fromHex('0x${(0xa1 + i).toRadixString(16).padLeft(40, '0')}');
  final names = ['jmsl', 'a-rather-long-account-name', 'Pantera', 'Citizen4'];
  final members = [
    for (var i = 0; i < names.length; i++) Contact(displayName: names[i], publicosAddress: addr(i), records: []),
  ];
  final org = Contact(
      displayName: 'publicos-developers', publicosAddress: addr(9), isOrgAccount: true, records: []);
  VoteHistoryItem vote(VoteStatus status, {String? reason}) => VoteHistoryItem(
        id: '1',
        orgAddress: addr(9).eip55With0x,
        actionType: VoteActionType.values[1],
        initiator: addr(0).eip55With0x,
        startTime: DateTime.now().subtract(const Duration(days: 45)),
        status: status,
        yesVotes: 1,
        requiredThreshold: 3,
        forVotes: 1,
        againstVotes: 1,
        abstainVotes: 1,
        voters: [addr(0).eip55With0x, addr(1).eip55With0x],
        parameters: const {},
        cancelReason: reason,
      );

  final screens = <String, Widget>{
    'members': _opens((c) => showMembersSheet(c, members: members, canMutate: true, subtitle: 'publicos-developers')),
    'voters': _opens((c) => showVotersSheet(c, vote: vote(VoteStatus.active), members: members)),
    'delegate': _opens((c) => showDelegateVoteSheet(c,
        orgAddress: addr(9).eip55With0x,
        myAddress: addr(0).eip55With0x,
        currentDelegatee: addr(1).eip55With0x,
        members: members)),
    'history': _opens((c) => showHistorySheet(c,
        orgAddress: addr(9).eip55With0x,
        history: [for (final s in VoteStatus.values) vote(s, reason: 'The members changed their mind about this one')],
        since: DateTime.now().subtract(const Duration(days: 7)))),
    'history_empty': _opens((c) => showHistorySheet(c,
        orgAddress: addr(9).eip55With0x, history: const [], since: DateTime.now().subtract(const Duration(days: 7)))),
    'children': _opens((c) => showChildrenSheet(c,
        parent: members[0], initialChildren: members.sublist(1), totalChildCount: 9, canVote: true)),
    'reason': _opens((c) {
      final l = AppLocalizations.of(c);
      askCancelReason(c,
          title: l.groupVotingViewStartVote, body: l.delegateVoteSheetBlurb, confirm: l.groupVotingViewStartVote);
    }),
    // With no network these open with their "could not load" line.
    for (final action in ManagementVoteAction.values)
      'form_${action.name}': _opens((c) => showProposalFormSheet(c, group: org, action: action)),
    'cancel_pick': _opens((c) => showCancelVotePickerSheet(c, org: org)),
    'tabs': _opens((c) => showManageProfileTabsSheet(context: c, contact: org, isOrgMember: true)),
  };

  for (final MapEntry(key: screen, value: page) in screens.entries) {
    for (final lang in ['en', 'es']) {
      for (final width in [320.0, 412.0]) {
        for (final scale in [1.0, 1.3, 2.0]) {
          final name = '${screen}_${lang}_${width.toInt()}_$scale';
          testWidgets(name, (t) async {
            t.view.devicePixelRatio = 1;
            t.view.physicalSize = Size(width, 1000);
            addTearDown(t.view.reset);
            final key = GlobalKey();
            await t.pumpWidget(RepaintBoundary(
              key: key,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ThemeData.dark(),
                locale: Locale(lang),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: page,
              ),
            ));
            if (find.text('open').evaluate().isNotEmpty) await t.tap(find.text('open'));
            for (var i = 0; i < 8; i++) {
              await t.pump(const Duration(milliseconds: 200));
            }
            if (_shots.isNotEmpty) {
              await t.runAsync(() async {
                final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
                final data = await (await box.toImage()).toByteData(format: ui.ImageByteFormat.png);
                File('$_shots/$name.png')
                  ..createSync(recursive: true)
                  ..writeAsBytesSync(data!.buffer.asUint8List());
              });
            }
            expect(t.takeException(), isNull);
          });
        }
      }
    }
  }
}
