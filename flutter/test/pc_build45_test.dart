// PC Always builds 45-46: "Save as One-Click Favorite?", "Name this PC" and the skins.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/desktop/widgets/pc_add_pc.dart';
import 'package:flutter_hbb/desktop/widgets/pc_fav_ask.dart';
import 'package:flutter_hbb/desktop/widgets/pc_skin.dart';

void main() {
  group('when to ask', () {
    bool ask(
            {bool adding = false,
            bool paired = true,
            bool was = false,
            Set<String> noAsk = const {}}) =>
        pcShouldAskFavorite(
            id: '123456789',
            adding: adding,
            paired: paired,
            wasFavorite: was,
            noAsk: noAsk);

    test('a paired PC that was not a Favorite is asked about', () {
      expect(ask(), isTrue);
    });
    test('never during "+ Add a PC" (it has its own name step)', () {
      expect(ask(adding: true), isFalse);
    });
    test('not when the PC was not remembered (no pairing, no tile)', () {
      expect(ask(paired: false), isFalse);
    });
    test('not when it was already a Favorite', () {
      expect(ask(was: true), isFalse);
    });
    test("not after Don't ask again for this PC, only for that PC", () {
      expect(ask(noAsk: {'123456789'}), isFalse);
      expect(ask(noAsk: {'987654321'}), isTrue);
    });
  });

  group('the card', () {
    Future<List<(PcFavAnswer, String)>> pump(WidgetTester tester) async {
      final got = <(PcFavAnswer, String)>[];
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Center(
                  child: PcFavAskBox(
                      initialName: '123 456 789',
                      onAnswer: (a, n) => got.add((a, n)))))));
      return got;
    }

    testWidgets('title, name pre-filled with the code, three buttons',
        (tester) async {
      await pump(tester);
      expect(find.text(kPcFavAskTitle), findsOneWidget);
      expect(find.text('Save as One-Click Favorite?'), findsOneWidget);
      expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          '123 456 789');
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
      expect(find.text("Don't ask again for this PC"), findsOneWidget);
    });

    testWidgets('Save gives the edited name', (tester) async {
      final got = await pump(tester);
      await tester.enterText(find.byType(TextField), 'Home PC');
      await tester.pump();
      await tester.tap(find.text('Save'));
      expect(got, [(PcFavAnswer.save, 'Home PC')]);
    });

    testWidgets('Save is off while the name is empty', (tester) async {
      final got = await pump(tester);
      await tester.enterText(find.byType(TextField), '  ');
      await tester.pump();
      await tester.tap(find.text('Save'));
      expect(got, isEmpty);
    });

    testWidgets("Not now and Don't ask again", (tester) async {
      final got = await pump(tester);
      await tester.tap(find.text('Not now'));
      await tester.tap(find.text("Don't ask again for this PC"));
      expect(got.map((e) => e.$1),
          [PcFavAnswer.notNow, PcFavAnswer.never]);
    });
  });

  group('skins', () {
    test('Electric Blue is gone; Purple, Black & Yellow and Blue stay', () {
      expect(PcSkin.all.map((s) => s.id), ['purple', 'yellow', 'blue']);
      expect(PcSkin.all.map((s) => s.name),
          isNot(contains('Electric Blue')));
    });
    test('a saved Electric Blue opens as Blue', () {
      expect(PcSkin.byId('electric-blue'), same(PcSkin.blue));
    });
    test('other saved values are unchanged', () {
      expect(PcSkin.byId('blue'), same(PcSkin.blue));
      expect(PcSkin.byId('yellow'), same(PcSkin.yellow));
      expect(PcSkin.byId('gold'), same(PcSkin.purple));
      expect(PcSkin.byId(''), same(PcSkin.purple));
      expect(PcSkin.byId('Electric Blue'), same(PcSkin.purple));
    });
  });

  // Build 46: the card was answered "Not now" by itself when the session's
  // content was rebuilt at the first picture.
  group('build 46: only a click answers', () {
    const id = '***REMOVED***';
    setUp(() {
      pcFavFavoriteIds = () => [];
      pcFavPairedIds = () => [id];
      pcFavNoAskIds = () => {};
      pcFavHoldOut = (_) {};
      pcFavAskSessionEnd(id);
    });

    Widget page(bool withCard) => MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 900,
                height: 600,
                child: Stack(children: [
                  if (withCard) const PcFavAskCard(peerId: id),
                ]))));

    testWidgets('card removed without an answer: kept, shown again',
        (tester) async {
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      pcFavAskSessionStart(id);
      pcFavAskAfterLogin(id);
      expect(pcFavAsk.value.containsKey(id), isTrue);
      await tester.pumpWidget(page(true));
      expect(find.text(kPcFavAskTitle), findsOneWidget);
      // Rebuilt (the first picture arrives): removed, then put back.
      await tester.pumpWidget(page(false));
      expect(pcFavAsk.value.containsKey(id), isTrue,
          reason: 'no answer may be recorded');
      await tester.pumpWidget(page(true));
      expect(find.text(kPcFavAskTitle), findsOneWidget);
    });

    test('a session closed with the card open records nothing', () {
      pcFavAskSessionStart(id);
      pcFavAskAfterLogin(id);
      pcFavAskSessionEnd(id);
      expect(pcFavAsk.value.containsKey(id), isFalse);
      // Not on the "Don't ask again" list, so the next session asks again.
      pcFavAskSessionStart(id);
      pcFavAskAfterLogin(id);
      expect(pcFavAsk.value.containsKey(id), isTrue);
    });

    test('a reconnect within one session does not ask twice', () {
      var holds = 0;
      pcFavHoldOut = (_) => holds++;
      pcFavAskSessionStart(id);
      pcFavAskAfterLogin(id);
      pcFavAskAfterLogin(id);
      expect(holds, 1);
    });

    test('each session decides afresh (reused window)', () {
      // First session: a Favorite, not asked.
      pcFavFavoriteIds = () => [id];
      pcFavAskSessionStart(id);
      pcFavAskAfterLogin(id);
      expect(pcFavAsk.value.containsKey(id), isFalse);
      pcFavAskSessionEnd(id);
      // Next session in the same window: no longer a Favorite, asked.
      pcFavFavoriteIds = () => [];
      pcFavAskSessionStart(id);
      pcFavAskAfterLogin(id);
      expect(pcFavAsk.value.containsKey(id), isTrue);
    });

    test("not asked when on the Don't ask again list", () {
      pcFavNoAskIds = () => {id};
      pcFavAskSessionStart(id);
      pcFavAskAfterLogin(id);
      expect(pcFavAsk.value.containsKey(id), isFalse);
    });
  });

  group('build 46: Name this PC is not skipped by a rebuild', () {
    testWidgets('removed and put back: still open, nothing saved',
        (tester) async {
      const id = '123456789';
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => pcNameAsk.value = {});
      Widget page(bool on) => MaterialApp(
          home: Scaffold(
              body: Stack(children: [if (on) const PcNameCover(peerId: id)])));
      pcNameAsk.value = {id: 'Office PC'};
      await tester.pumpWidget(page(true));
      expect(find.text('Name this PC'), findsOneWidget);
      await tester.pumpWidget(page(false));
      expect(pcNameAsk.value[id], 'Office PC',
          reason: 'a rebuild must not count as Skip');
      await tester.pumpWidget(page(true));
      expect(find.text('Name this PC'), findsOneWidget);
    });
  });
}
