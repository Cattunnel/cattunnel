import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/feature/settings/readme/readme_screen.dart';

Future<List<Widget>> _render(WidgetTester tester, String markdown) async {
  late List<Widget> widgets;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          widgets = renderReadmeMarkdown(context, markdown);
          return const SizedBox();
        },
      ),
    ),
  );
  return widgets;
}

Iterable<Text> _texts(List<Widget> widgets) sync* {
  for (final w in widgets) {
    if (w is Padding && w.child is SingleChildScrollView) {
      final child = (w.child! as SingleChildScrollView).child;
      if (child is Text) yield child;
    }
  }
}

const _emDash = '\u2014';

void main() {
  testWidgets('a fenced block becomes one monospace text that keeps its lines and spaces', (tester) async {
    const diagram = ' client      server\n   |== GET ==>|\n   |<== 200 ===|';
    final widgets = await _render(tester, 'Before\n\n```text\n$diagram\n```\n\nAfter');

    final blocks = _texts(widgets).toList();
    expect(blocks, hasLength(1));
    expect(blocks.single.data, diagram);
    expect(blocks.single.softWrap, isFalse);
    expect(blocks.single.style?.fontFamily, 'monospace');
  });

  testWidgets('lines inside a fence are not read as headings or bullets', (tester) async {
    final widgets = await _render(tester, '```\n# not a heading\n- not a bullet\n```');

    expect(widgets, hasLength(1));
    expect(_texts(widgets).single.data, '# not a heading\n- not a bullet');
  });

  testWidgets('an unclosed fence still shows its lines', (tester) async {
    final widgets = await _render(tester, '```\nline 1\nline 2');

    expect(_texts(widgets).single.data, 'line 1\nline 2');
  });

  test('every help page exists in ru and en, with closed fences and no em dashes', () {
    for (final name in ['README', 'CONNECTION', 'PROTOCOLS']) {
      for (final lang in ['ru', 'en']) {
        final text = File('assets/readme/$name.$lang.md').readAsStringSync();
        final fences = text.split('\n').where((l) => l.trimLeft().startsWith('```')).length;
        expect(fences.isEven, isTrue, reason: '$name.$lang.md has an unclosed fence');
        expect(text.contains(_emDash), isFalse, reason: '$name.$lang.md has an em dash');
      }
    }
  });
}
