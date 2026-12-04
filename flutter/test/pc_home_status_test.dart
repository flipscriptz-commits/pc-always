// PC Always: the home status dot (pcHomeStatus in pc_always_widgets.dart).
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  (bool, String) st(
          {bool stick = false,
          bool installed = true,
          bool stopped = false,
          int status = 1,
          int secs = 60}) =>
      pcHomeStatus(
          stick: stick,
          installed: installed,
          stopped: stopped,
          status: status,
          secsSinceStart: secs);

  test('green only when the service runs and is registered', () {
    expect(st(), (true, ''));
    expect(st(status: 0), (false, "Can't reach server"));
    expect(st(status: -1), (false, 'Service not running'));
    expect(st(stopped: true), (false, 'Service not running'));
    expect(st(installed: false), (false, 'Not installed'));
  });

  test('not registered yet right after start-up is "Connecting…"', () {
    expect(st(status: 0, secs: 3), (false, 'Connecting…'));
  });

  test('the USB stick has no service: no red dot', () {
    expect(st(stick: true, installed: false, status: -1), (true, ''));
  });
}
