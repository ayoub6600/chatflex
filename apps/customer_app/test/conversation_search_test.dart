import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/chat/conversation_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class SearchApi extends ChatFlexApiClient {
  SearchApi() : super(baseUrl: 'https://example.test');

  @override
  Future<List<Map<String, dynamic>>> conversations({String? query}) async {
    if (query == 'خطأ') throw Exception('offline');
    if (query == 'فارغ') return [];
    return [
      {'id': 7, 'title': 'تقرير المبيعات'},
    ];
  }
}

void main() {
  testWidgets('search displays results, empty and error states', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: ConversationSearch(api: SearchApi())),
        ),
      ),
    );
    expect(find.text('اكتب كلمة للبحث في محادثاتك المحفوظة.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'مبيعات');
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('تقرير المبيعات'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'فارغ');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('لا توجد محادثات مطابقة.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'خطأ');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(
      find.text('تعذّر البحث. تحقق من الاتصال وحاول مجددًا.'),
      findsOneWidget,
    );
  });
}
