// PC Always: only the installed app asks for the PC PIN (pcCanAskPin in
// pc_pin_setup.dart). Build 28 bug: the single-file EXE, run over an older
// install, asked from its AppData copy, which the service refuses.
import 'package:flutter_hbb/desktop/widgets/pc_pin_setup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const installDir = r'C:\Program Files\PCAlways\';

  test('the installed app asks', () {
    expect(
        pcCanAskPin(
            exe: r'C:\Program Files\PCAlways\PCAlways.exe',
            installDir: installDir,
            installedIsOlder: false),
        isTrue);
    // Case and slashes do not matter.
    expect(
        pcCanAskPin(
            exe: 'c:/program files/pcalways/PCAlways.exe',
            installDir: r'C:\Program Files\PCAlways',
            installedIsOlder: false),
        isTrue);
  });

  test('the EXE copy in AppData never asks (home shows Click to upgrade)', () {
    expect(
        pcCanAskPin(
            exe: r'C:\Users\me\AppData\Local\PCAlways\PCAlways.exe',
            installDir: installDir,
            installedIsOlder: true),
        isFalse);
    expect(
        pcCanAskPin(
            exe: r'C:\Users\me\AppData\Local\PCAlways\PCAlways.exe',
            installDir: installDir,
            installedIsOlder: false),
        isFalse);
  });

  test('an older install never asks', () {
    expect(
        pcCanAskPin(
            exe: r'C:\Program Files\PCAlways\PCAlways.exe',
            installDir: installDir,
            installedIsOlder: true),
        isFalse);
  });

  test('no install path: no PIN prompt', () {
    expect(
        pcCanAskPin(
            exe: r'C:\Program Files\PCAlways\PCAlways.exe',
            installDir: '',
            installedIsOlder: false),
        isFalse);
  });
}
