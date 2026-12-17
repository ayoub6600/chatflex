import 'package:chatflex_customer/src/features/chat/share_reply.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const reply =
      'باهي، هذي رسمتك 👌\n\n'
      '![صورة من ChatFlex](https://chatflex.aljidartech.com/api/v1/pictures/abc.jpg)\n'
      '[[DREW:231962:Waist-up portrait of the exact same man, white dentist coat.]]';

  test('a shared drawing reply has no English prompt and no links', () {
    expect(shareableText(reply), 'باهي، هذي رسمتك 👌');
  });

  test('the drawing itself is what gets shared', () {
    expect(sharedPictures(reply), [
      Uri.parse('https://chatflex.aljidartech.com/api/v1/pictures/abc.jpg'),
    ]);
    expect(sharedPictures('رد بلا صور'), isEmpty);
  });
}
