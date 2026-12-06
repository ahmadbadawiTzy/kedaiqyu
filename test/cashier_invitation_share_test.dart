import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kedaiqyu/screens/settings_screens.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  test('buildCashierInvitationMessage includes store name, username, and code', () {
    final msgWithStore = buildCashierInvitationMessage(
      username: 'kasir.budi',
      code: 'K7MD-4X9T-P6QW',
      storeName: 'Toko Berkah',
    );
    expect(msgWithStore, contains('Toko Berkah'));
    expect(msgWithStore, contains('kasir.budi'));
    expect(msgWithStore, contains('K7MD-4X9T-P6QW'));
    expect(msgWithStore, contains('KedaiQyu'));

    final msgNoStore = buildCashierInvitationMessage(
      username: 'kasir.budi',
      code: 'K7MD-4X9T-P6QW',
    );
    expect(msgNoStore, contains('kasir.budi'));
    expect(msgNoStore, contains('K7MD-4X9T-P6QW'));
  });

  group('CashierInvitationDialog', () {
    String? clipboardText;

    setUp(() {
      clipboardText = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboardText = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets('Salin Kode copies code and shows feedback', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CashierInvitationDialog(
              username: 'kasir.budi',
              code: 'K7MD-4X9T-P6QW',
              storeName: 'Toko Berkah',
            ),
          ),
        ),
      );

      expect(find.text('K7MD-4X9T-P6QW'), findsOneWidget);
      await tester.tap(find.text('Salin Kode'));
      await tester.pump();

      expect(clipboardText, 'K7MD-4X9T-P6QW');
      expect(find.text('Kode undangan disalin.'), findsOneWidget);
    });

    testWidgets('Bagikan Undangan invokes share and falls back to clipboard on error', (
      tester,
    ) async {
      String? sharedText;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CashierInvitationDialog(
              username: 'kasir.budi',
              code: 'K7MD-4X9T-P6QW',
              storeName: 'Toko Berkah',
              onShare: (text) async {
                sharedText = text;
                return const ShareResult('', ShareResultStatus.success);
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Bagikan Undangan'));
      await tester.pump();
      expect(sharedText, contains('K7MD-4X9T-P6QW'));
      expect(sharedText, contains('Toko Berkah'));
      expect(clipboardText, isNull);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CashierInvitationDialog(
              username: 'kasir.budi',
              code: 'K7MD-4X9T-P6QW',
              storeName: 'Toko Berkah',
              onShare: (_) async => throw Exception('Share unavailable'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Bagikan Undangan'));
      await tester.pump();
      expect(clipboardText, contains('K7MD-4X9T-P6QW'));
      expect(
        find.text('Share tidak tersedia. Pesan undangan disalin.'),
        findsOneWidget,
      );
    });
  });
}
