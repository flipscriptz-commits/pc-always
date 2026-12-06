// PC Always build 39: skins (removed ones fall back to Purple, the default)
// and the stick's footer.
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_skin.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Purple is the default skin', () {
    expect(PcSkin.fallback.id, 'purple');
    expect(PcSkin.byId('').id, 'purple');
  });

  test('a saved removed skin loads as Purple', () {
    for (final id in [
      'midnight-lime',
      'violet-mint',
      'teal-amber',
      'turquoise-coral',
      'gold',
    ]) {
      expect(PcSkin.byId(id).id, 'purple', reason: id);
    }
  });

  test('only Purple, Electric Blue, Black & Yellow and Blue are left', () {
    expect(PcSkin.all.map((s) => s.id).toList(),
        ['purple', 'electric-blue', 'yellow', 'blue']);
    expect(PcSkin.byId('electric-blue').id, 'electric-blue');
  });

  test('stick footer', () {
    expect(kPcPortableNote, 'To reach this PC remotely, install PC Always.');
    expect(kPcPortableNote.contains('connects out only'), isFalse);
  });
}
