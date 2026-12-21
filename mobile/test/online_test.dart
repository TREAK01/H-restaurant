import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hejiali/main.dart';
import 'package:hejiali/data/gateway.dart';

void main() {
  test('不允许明文、嵌入账号或外部路径的服务器入口', () {
    for (final url in [
      'http://localhost',
      'https://a@localhost',
      'https://localhost/api',
      'https://localhost?x=1',
    ]) {
      expect(() => Gateway({'url': url}), throwsA(isA<FamilyFailure>()));
    }
    expect(
      operationKey(),
      matches(
        RegExp(
          r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
        ),
      ),
    );
  });
  testWidgets('在线入口只读取安全存储，换机不输入昵称', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    const channel = MethodChannel('hejiali/local');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const HejialiApp());
    await tester.pumpAndSettle();
    expect(find.text('昵称'), findsOneWidget);
    expect(find.text('绑定码（15 分钟内有效）'), findsOneWidget);
    expect(find.textContaining('预览'), findsNothing);
    expect(find.textContaining('小林'), findsNothing);
    expect(find.textContaining('白米饭'), findsNothing);
    await tester.tap(find.text('换机找回原身份'));
    await tester.pumpAndSettle();
    expect(find.text('昵称'), findsNothing);
    expect(find.text('换机码'), findsOneWidget);
    expect(calls, ['readSession']);
  });
}
