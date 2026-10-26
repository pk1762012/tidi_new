import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/service/FirebaseSessionGuard.dart';

void main() {
  test('a Firebase login for the same email is kept', () {
    expect(isForeignFirebaseEmail('Someone@Gmail.com ', 'someone@gmail.com'), isFalse);
  });

  test('another account, or no email at all, is foreign', () {
    expect(isForeignFirebaseEmail('other@gmail.com', 'someone@gmail.com'), isTrue);
    expect(isForeignFirebaseEmail(null, 'phone_919876543210@tidi.noemail.alphaquark.in'), isTrue);
  });

  test('without an app email there is nothing to compare', () {
    expect(isForeignFirebaseEmail('other@gmail.com', ''), isFalse);
    expect(isForeignFirebaseEmail('other@gmail.com', null), isFalse);
  });
}
