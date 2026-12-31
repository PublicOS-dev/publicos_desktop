import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/onboarding/profile_kit.dart';
import 'package:publicos_core/publicos_core.dart';

/// The welcome tour only dresses a profile nobody has touched.
void main() {
  Contact who(List<Record> records) => Contact(
        displayName: 'luna',
        records: records,
      );
  Record set(String key, String value) =>
      Record.asSettings(key: key, value: value, isSystem: true);

  test('nothing on it', () => expect(isUntouched(who([])), isTrue));
  test('emptied records are nothing',
      () => expect(isUntouched(who([set('profile.avatar', '')])), isTrue));
  for (final (key, value) in [
    ('profile.avatar', 'https://a/b.png'),
    ('profile.avatar.nft', '{}'),
    ('profile.banner', 'https://a/b.png'),
    ('profile.banner.nft', '{}'),
    ('_osux_profile_background_url_', 'https://a/b.png'),
    ('color', '4284940154'),
  ]) {
    test('one record is enough: $key',
        () => expect(isUntouched(who([set(key, value)])), isFalse));
  }
  test('a bio or a card is enough', () {
    for (final key in ['bio', 'card.mine']) {
      expect(
          isUntouched(who([Record.asProfile(key: key, value: 'hi')])), isFalse);
    }
  });
}
