import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('release manifest declares internet permissions', () async {
    final manifest = await File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsString();
    final strings = await File(
      'android/app/src/main/res/values/strings.xml',
    ).readAsString();

    expect(
      manifest,
      contains('android.permission.INTERNET'),
    );
    expect(
      manifest,
      contains('android.permission.ACCESS_NETWORK_STATE'),
    );
    expect(manifest, contains('android:label="@string/app_name"'));
    expect(strings, contains('<string name="app_name">Astra</string>'));
  });
}
