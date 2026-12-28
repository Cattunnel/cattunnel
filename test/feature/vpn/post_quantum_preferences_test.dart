import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/data/domain/post_quantum_preferences.dart';

void main() {
  test('post-quantum TLS defaults to true and persists toggle', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(PostQuantumPreferences.enabled(prefs), isTrue);

    await PostQuantumPreferences.setEnabled(prefs, false);
    expect(PostQuantumPreferences.enabled(prefs), isFalse);

    await PostQuantumPreferences.setEnabled(prefs, true);
    expect(PostQuantumPreferences.enabled(prefs), isTrue);
  });
}
