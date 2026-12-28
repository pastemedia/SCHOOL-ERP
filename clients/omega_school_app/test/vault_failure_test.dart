import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/core/storage/secure_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Unavailable platform vault does not silently save a session', () async {
    final vault = SecureVault();
    await expectLater(vault.write('refresh_token', 'synthetic'), throwsStateError);
    expect(vault.storageWarning.value, isNotNull);
    expect(await vault.read('refresh_token'), isNull);
    await expectLater(vault.clearAll(), throwsA(anything));
    expect(vault.storageWarning.value, contains('sign-out incomplete'));
  });
}
