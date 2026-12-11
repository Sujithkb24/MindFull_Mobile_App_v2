import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindfull_app/core/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('screenshots are allowed by default', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [prefsProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);

    expect(container.read(hideInRecentsProvider), isFalse);
  });

  test('an explicit hide-in-recents preference remains respected', () async {
    SharedPreferences.setMockInitialValues({'hideInRecents': true});
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [prefsProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);

    expect(container.read(hideInRecentsProvider), isTrue);
  });
}
