import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/feeds/comment_rules_sheet.dart';
import 'package:publicos_desktop/widgets/flag_sheet.dart';
import 'package:publicos_desktop/widgets/transactions/subscribe_sheet.dart';
import 'package:publicos_desktop/widgets/feeds/add_custom_feed_sheet.dart';
import 'package:publicos_desktop/widgets/feeds/add_to_lists_sheet.dart';
import 'package:publicos_desktop/widgets/feeds/bookmark_lists_sheet.dart';
import 'package:publicos_desktop/widgets/feeds/edit_list_sheet.dart';
import 'package:publicos_desktop/widgets/feeds/feeds_settings_sheet.dart';
import 'package:publicos_desktop/widgets/feeds/manage_lists_sheet.dart';
import 'package:publicos_desktop/widgets/feeds/post_card.dart' show PostLayoutMode;
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/screens/channel_settings_page.dart';
import 'package:publicos_desktop/screens/compose_post_page.dart';
import 'package:publicos_desktop/screens/manage_plans_page.dart';
import 'package:publicos_desktop/widgets/feeds/post_source_details_page.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Feeds tab's sheets at large text in a narrow window, in both
/// languages: nothing overflows.
/// `--dart-define=SHOTS=<folder>` also saves a picture of each.
const _shots = String.fromEnvironment('SHOTS');

/// A page whose one button opens a sheet.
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
    for (final family in ['SpaceGrotesk', 'Roboto']) {
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  final day = DateTime(2026, 12, 31);
  FeedList list(int id, String name) => FeedList(id: id, name: name, sessionAddress: '', createdAt: day, updatedAt: day);
  final lists = [list(1, 'News'), list(2, 'a-rather-long-list-name-of-a-friend')];
  final channel = Channel.fromJson({
    'uid': 'u1', 'name': 'A channel with a rather long title', 'slug': 'a-rather-long-channel-slug',
    'description': 'What it is about, in one line or two', 'comment_identity': 'standing', 'reaction_identity': 'standing',
  });
  final screens = <String, Widget>{
    'plans': ManagePlansPage(channel: channel),
    'chanset': ChannelSettingsPage(channel: channel),
    'drawer:chsDrawerBlocked': ChannelSettingsPage(channel: channel),
    'drawer:chsDrawerMonetization': ChannelSettingsPage(channel: channel),
    'drawer:chsDrawerPost': ChannelSettingsPage(channel: channel),
    'drawer:chsDrawerRead': ChannelSettingsPage(channel: channel),
    'drawer:chsDrawerTalk': ChannelSettingsPage(channel: channel),
    'drawer:chsDrawerVisibility': ChannelSettingsPage(channel: channel),
    'source': PostSourceDetailsPage(post: Post(title: 'A post', createdAt: DateTime(2026))),
    'compose': ComposePostPage(channels: [channel], initialChannel: channel),
    // These three open with no network, so with their "could not load" state.
    'comments': _opens((c) => showCommentRulesSheet(c, post: Post(title: 'A post', createdAt: DateTime(2026)), slug: 'news')),
    'report': _opens((c) => showFlagSheet(c,
        owner: EthereumAddress.fromHex('0x00000000000000000000000000000000000000a1'), kind: FlagTargetKind.post)),
    'subscribe': _opens((c) => showSubscribeSheet(context: c,
        entry: const ChannelAccessEntry(chainId: 4489, feedId: 1, payable: true),
        channelName: 'A channel with a rather long title')),
    'custom': _opens((c) => showAddCustomFeedSheet(c)),
    'addto': _opens((c) => showAddToListsSheet(c,
        feedUrl: 'https://feeds.example.com/api/0x00000000000000000000000000000000000000a1/channels/news/json',
        feedTitle: 'A channel with a rather long title', feedDescription: 'What it is about, in one line or two')),
    'savemark': _opens((c) => showSaveToBookmarkListsSheet(c, current: const {})),
    'marks': _opens((c) => showBookmarkListsSheet(c)),
    'newlist': _opens((c) => showEditListSheet(c)),
    'editlist': _opens((c) => showEditListSheet(c, existing: lists.last)),
    'settings': Scaffold(
        body: FeedsSettingsView(
            titleSize: 18, bodySize: 15, trimChars: 300, layoutMode: PostLayoutMode.values.first, lists: lists,
            onTitleChanged: (_) {}, onBodyChanged: (_) {}, onTrimChanged: (_) {}, onLayoutChanged: (_) {},
            onAutoSigninChanged: (_) {}, readingWidth: 700, onReadingWidthChanged: (_) {}, onBack: () {})),
    'lists': _opens((c) => showManageListsSheet(c, lists: lists, onListsChanged: () {})),
    'onelist': _opens((c) => showManageListSheet(c, list: lists.last, onChanged: () {})),
  };

  for (final MapEntry(key: screen, value: page) in screens.entries) {
    for (final lang in ['en', 'es']) {
      for (final width in [412.0, 700.0]) {
        for (final scale in [1.0, 1.3, 2.0]) {
          final name = '${screen.replaceAll(':', '-')}_${lang}_${width.toInt()}_$scale';
          testWidgets(name, (t) async {
            t.view.devicePixelRatio = 1;
            t.view.physicalSize = Size(width, 700);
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
            if (screen.startsWith('drawer:')) {
              // the settings page with one of its drawers open
              await t.pump(const Duration(milliseconds: 400));
              final l10n = lookupAppLocalizations(Locale(lang));
              final title = find.text(switch (screen) {
                'drawer:chsDrawerBlocked' => l10n.chsDrawerBlocked,
                'drawer:chsDrawerMonetization' => l10n.chsDrawerMonetization,
                'drawer:chsDrawerPost' => l10n.chsDrawerPost,
                'drawer:chsDrawerRead' => l10n.chsDrawerRead,
                'drawer:chsDrawerTalk' => l10n.chsDrawerTalk,
                'drawer:chsDrawerVisibility' => l10n.chsDrawerVisibility,
                _ => '',
              });
              await t.scrollUntilVisible(title, 150, scrollable: find.byType(Scrollable).first);
              await t.ensureVisible(title);
              await t.pump();
              await t.tap(title);
            }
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
