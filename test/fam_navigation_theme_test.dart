import 'package:alumni_connect/fam_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('navigation stays legible at compact size and large text: $brightness', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final theme = famTheme(brightness: brightness);
      final colors = theme.colorScheme;
      final nav = theme.navigationBarTheme;
      expect(nav.indicatorShape, isA<StadiumBorder>());
      expect(nav.iconTheme!.resolve({WidgetState.selected})!.color, colors.primary);
      expect(nav.iconTheme!.resolve({})!.color, colors.onSurfaceVariant);
      expect(nav.labelTextStyle!.resolve({WidgetState.selected})!.fontWeight, FontWeight.w700);
      expect(nav.labelTextStyle!.resolve({})!.fontWeight, FontWeight.w500);
      var selection = 0;
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: StatefulBuilder(builder: (context, update) => Scaffold(
          bottomNavigationBar: NavigationBar(
            selectedIndex: selection,
            onDestinationSelected: (index) => update(() => selection = index),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Beranda'),
              NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups_rounded), label: 'Alumni'),
              NavigationDestination(icon: Icon(Icons.account_circle_outlined), selectedIcon: Icon(Icons.account_circle_rounded), label: 'Profil'),
              NavigationDestination(icon: Icon(Icons.notifications_none_rounded), selectedIcon: Icon(Icons.notifications_rounded), label: 'Notifikasi'),
              NavigationDestination(icon: Icon(Icons.chat_bubble_outline_rounded), selectedIcon: Icon(Icons.chat_bubble_rounded), label: 'Inbox'),
            ],
          ),
        )),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      expect(selection, 4);
      expect(tester.takeException(), isNull);
    });
  }
}
