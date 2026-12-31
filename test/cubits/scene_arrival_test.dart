import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';

// QUES-48: rooms arrive (vault: Animations and Transitions).
void main() {
  group('SceneArrival timing', () {
    test('arrivals set off 120ms apart; labels follow each landing', () {
      expect(SceneArrival.delayFor(0), Duration.zero);
      expect(SceneArrival.delayFor(2), const Duration(milliseconds: 240));
      expect(SceneArrival.labelDelayFor(1), const Duration(milliseconds: 620));
    });

    test('a room is fresh for a minute after it was made', () {
      final made = DateTime(2026, 12, 31, 12);
      expect(SceneArrival.isFresh(made, made.add(const Duration(seconds: 59))),
          isTrue);
      expect(SceneArrival.isFresh(made, made.add(const Duration(minutes: 1))),
          isFalse);
    });
  });

  group('SceneArrivalIn', () {
    Widget host(Widget child) => Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: SizedBox(width: 40, height: 40, child: child)));
    const box = ColoredBox(key: Key('box'), color: Colors.red);

    Offset shift(WidgetTester tester) {
      final t = tester.widgetList<Transform>(find.ancestor(
          of: find.byKey(const Key('box')), matching: find.byType(Transform)));
      if (t.isEmpty) return Offset.zero;
      final m = t.first.transform;
      return Offset(m.getTranslation().x, m.getTranslation().y);
    }

    double opacity(WidgetTester tester) {
      final o = tester.widgetList<Opacity>(find.ancestor(
          of: find.byKey(const Key('box')), matching: find.byType(Opacity)));
      return o.isEmpty ? 1 : o.first.opacity;
    }

    testWidgets('disabled: just shows the child', (tester) async {
      await tester.pumpWidget(host(
          const SceneArrivalIn(enabled: false, distance: 300, child: box)));
      expect(opacity(tester), 1);
      expect(shift(tester), Offset.zero);
    });

    testWidgets('hidden while it waits, then walks in from the right',
        (tester) async {
      await tester.pumpWidget(host(const SceneArrivalIn(
          enabled: true,
          delay: Duration(milliseconds: 240),
          distance: 300,
          child: box)));
      expect(opacity(tester), 0);
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump(const Duration(milliseconds: 100));
      final mid = shift(tester).dx;
      expect(mid, greaterThan(0));
      expect(mid, lessThan(300));
      expect(mid, mid.roundToDouble(), reason: 'whole points only');
      await tester.pumpAndSettle();
      expect(shift(tester), Offset.zero);
    });

    testWidgets('fadeOnly fades in after its delay', (tester) async {
      await tester.pumpWidget(host(const SceneArrivalIn(
          enabled: true,
          fadeOnly: true,
          delay: Duration(milliseconds: 500),
          child: box)));
      expect(opacity(tester), 0);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(opacity(tester), 1);
    });
  });

  testWidgets('SceneHandOver: the new scene shows at once under the old one',
      (tester) async {
    Widget scene(String id) => ColoredBox(key: ValueKey(id), color: Colors.red);
    Widget host(Widget child) => Directionality(
        textDirection: TextDirection.ltr, child: SceneHandOver(child: child));
    double opacityOf(String id) => tester
        .widget<Opacity>(find
            .ancestor(
                of: find.byKey(ValueKey(id)), matching: find.byType(Opacity))
            .first)
        .opacity;

    await tester.pumpWidget(host(scene('old')));
    await tester.pumpWidget(host(scene('new')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacityOf('new'), 1);
    expect(opacityOf('old'), closeTo(0.5, 0.05));
    // The old scene is drawn last, on top.
    final stack = tester.widget<Stack>(find
        .ancestor(
            of: find.byKey(const ValueKey('old')), matching: find.byType(Stack))
        .first);
    expect(stack.children.last.key, isNot(const ValueKey('new')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('old')), findsNothing);
  });
}
