import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leitor_livros/widgets/reader_chrome.dart';

void main() {
  testWidgets('a barra do topo não cobre o conteúdo', (tester) async {
    final visible = ValueNotifier<bool>(true);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderChrome(
            visible: visible,
            top: AppBar(title: const Text('Livro')),
            bottom: const SizedBox(height: 48),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(AppBar)).height, kToolbarHeight);
    await tester.tapAt(tester.getCenter(find.byType(Scaffold)));
    expect(taps, 1);
  });
}
