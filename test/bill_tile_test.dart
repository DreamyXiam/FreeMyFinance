import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/auto_capture.dart';
import 'package:free_my_finance/be_ui.dart';
import 'package:free_my_finance/ledger.dart';
import 'package:free_my_finance/main.dart';

void main() {
  testWidgets(
    'EntryTile uses edit pen icon and supports right-to-left swipe delete',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'last_seen_app_version_v1': '99.0.0',
        'has_seen_initial_auth_v1': true,
        'onboarding_never_show_v1': true,
        'new_year_2027_auto_shown_v1': true,
        'spring_festival_2027_auto_shown_v1': true,
      });
      final ledger = await Ledger.load();
      await ledger.addAccount(Account(id: 'a1', name: '现金', openingCents: 0));
      final entry = Entry(
        id: 'e-1',
        accountId: 'a1',
        cents: 3200,
        income: false,
        category: '餐饮',
        note: '午饭',
        date: DateTime(2026, 12, 11),
      );
      var edited = false;
      var confirmed = false;
      var deleted = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: beTheme(),
          home: Scaffold(
            body: EntryTile(
              entry: entry,
              ledger: ledger,
              onEdit: () => edited = true,
              onConfirmDelete: () async {
                confirmed = true;
                return true;
              },
              onDelete: () => deleted = true,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.more_horiz), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pump();
      expect(edited, isTrue);

      await tester.drag(find.byType(EntryTile), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
      expect(deleted, isTrue);
    },
  );

  testWidgets(
    'PendingCaptureTile renders dashed bill item with confirm, edit and swipe ignore',
    (tester) async {
      final payment = ParsedPayment(
        id: 'cap-1',
        source: CaptureSource.alipay,
        cents: 1850,
        income: false,
        merchant: '瑞幸咖啡',
        paymentMethod: '余额宝',
        rawTitle: '付款成功',
        rawText: '付款18.50元',
        capturedAt: DateTime(2026, 12, 11, 14, 30),
      );
      var confirmed = false;
      var edited = false;
      var dismissed = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: beDarkTheme(),
          home: Scaffold(
            body: PendingCaptureTile(
              payment: payment,
              suggestedCategory: '餐饮',
              onConfirm: () => confirmed = true,
              onEdit: () => edited = true,
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      );

      expect(find.text('待确认 · 支付宝'), findsOneWidget);
      expect(find.text('瑞幸咖啡'), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

      await tester.tap(find.byIcon(Icons.check_circle_outline_rounded));
      await tester.pump();
      expect(confirmed, isTrue);

      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pump();
      expect(edited, isTrue);

      await tester.drag(find.byType(PendingCaptureTile), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);
    },
  );

  testWidgets(
    'Accounts tab uses edit pen, supports reorderAccount, and swipe-to-delete',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'last_seen_app_version_v1': '99.0.0',
        'has_seen_initial_auth_v1': true,
        'onboarding_never_show_v1': true,
        'new_year_2027_auto_shown_v1': true,
        'spring_festival_2027_auto_shown_v1': true,
      });
      final ledger = await Ledger.load();
      await ledger.addAccount(Account(id: 'a1', name: '招商储蓄卡', openingCents: 10000));
      await ledger.addAccount(Account(id: 'a2', name: '微信零钱', openingCents: 5000));

      await ledger.reorderAccount(0, 1);
      expect(ledger.accounts.map((a) => a.id).toList(), ['a2', 'a1']);

      await tester.pumpWidget(
        MaterialApp(
          theme: beTheme(),
          home: Home(ledger: ledger),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('账户'));
      await tester.pumpAndSettle();

      expect(find.byType(PopupMenuButton<String>), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsNWidgets(2));
      expect(find.byType(ReorderableDelayedDragStartListener), findsNWidgets(2));

      // Swipe right-to-left to delete 微信零钱
      await tester.drag(find.text('微信零钱'), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('删除账户？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(ledger.accounts.length, 2);
    },
  );
}
