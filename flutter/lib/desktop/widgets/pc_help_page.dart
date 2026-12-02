// PC Always help page, opened from the gear menu. Plain-language instructions
// in the home screen's dark style, with a Back button (Escape also goes back).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';

class PcHelpPage extends StatelessWidget {
  const PcHelpPage({Key? key, required this.onBack}) : super(key: key);
  final VoidCallback onBack;

  static const _body = TextStyle(
      fontFamily: kPcUiFont, fontSize: 13.5, height: 1.55, color: Color(0xFFC8C8C8));
  static const _bold = TextStyle(fontWeight: FontWeight.w600, color: Colors.white);

  /// Paragraph where *words between asterisks* are shown in bold white.
  static Widget _p(String text, {double indent = 32}) {
    final parts = text.split('*');
    return Padding(
      padding: EdgeInsets.only(left: indent, bottom: 6),
      child: Text.rich(
        TextSpan(children: [
          for (var i = 0; i < parts.length; i++)
            TextSpan(text: parts[i], style: i.isOdd ? _bold : null),
        ]),
        style: _body,
      ),
    );
  }

  static Widget _bullet(Widget marker, String text, double indent) {
    return Padding(
      padding: EdgeInsets.only(left: indent, bottom: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 7, right: 9), child: marker),
        Expanded(child: _p(text, indent: 0)),
      ]),
    );
  }

  static Widget _dot(Color c, double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle));

  Widget _section(int n, String title, List<Widget> children, bool last) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: Color(0xFF1A1A1A)))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  color: PcColors.yellow, shape: BoxShape.circle),
              child: Text('$n',
                  style: const TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: PcColors.ink)),
            ),
            const SizedBox(width: 10),
            Text(title,
                style: const TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
          ]),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }

  List<Widget> _sections(double indent) {
    Widget p(String t) => _p(t, indent: indent);
    final sections = <List<Object>>[
      [
        'Getting started',
        [
          p('Install PC Always on the PC you want to reach. It starts by itself with Windows, so just leave that PC switched on and connected to the internet.'),
        ]
      ],
      [
        'Connecting',
        [
          p("Type the other PC's code into *Enter code* and click *Connect*. If that PC asks for a password, type the one its owner gives you."),
        ]
      ],
      [
        'Your code',
        [
          p("Your own code is shown as *This PC's code*, under the Connect button (or along the bottom in a small window). Click the copy icon next to it, then send it to the person who will connect, for example by text message."),
          p('To share a one-time password as well, open the gear menu and choose *Share this PC with someone you trust*.'),
        ]
      ],
      [
        'Using the USB stick',
        [
          p('Unzip the portable version onto a USB stick, open the *PC-Always* folder and run *PC Always*. Nothing is installed: you can use it on any Windows computer, and your saved PCs stay on the stick.'),
          p('Others can only connect to a computer while PC Always is open on it from the stick.'),
        ]
      ],
      [
        'Saved PCs',
        [
          p("Open the gear menu and choose *Recent & saved PCs*. Every PC you've connected to is listed there; click one to connect again. To keep a PC at hand, open its menu (⋮) and choose *Add to Favorites*."),
        ]
      ],
      [
        'Troubleshooting',
        [
          _bullet(_dot(PcColors.green, 9), '*Green*: ready. Others can reach this PC.', indent),
          _bullet(_dot(kColorWarn, 9), "*Orange*: connecting, or the PC Always service isn't running.", indent),
          _bullet(_dot(const Color(0xFFE04F5F), 9), "*Red*: can't reach the PC Always server. Check the internet connection.", indent),
          const SizedBox(height: 4),
          p("*Service isn't running?* Click *Start service* next to the status (bottom-left of the big window), or open *Settings* from the gear menu and start it there. Restarting the PC also starts it."),
          p('*Connection fails?* Check that:'),
          _bullet(_dot(PcColors.yellow, 5), 'the code is typed correctly (ask them to read it out again);', indent),
          _bullet(_dot(PcColors.yellow, 5), 'the other PC is switched on, online, and PC Always shows a green dot there;', indent),
          _bullet(_dot(PcColors.yellow, 5), 'you used the right password, if one was asked for;', indent),
          _bullet(_dot(PcColors.yellow, 5), "a firewall or work network isn't blocking PC Always.", indent),
        ]
      ],
    ];
    return [
      for (var i = 0; i < sections.length; i++)
        _section(i + 1, sections[i][0] as String, sections[i][1] as List<Widget>,
            i == sections.length - 1),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onBack},
      child: Focus(
        autofocus: true,
        child: Container(
          color: PcColors.bg,
          child: LayoutBuilder(builder: (context, c) {
            final small = c.maxWidth < 560;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 18, 6),
                  child: Row(children: [
                    OutlinedButton.icon(
                      onPressed: onBack,
                      icon: const Icon(Icons.chevron_left_rounded, size: 18),
                      label: const Text('Back'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.only(left: 6, right: 10),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                            fontFamily: kPcUiFont,
                            fontSize: 13,
                            fontWeight: FontWeight.w600),
                      ).copyWith(
                        foregroundColor: WidgetStateProperty.resolveWith((s) =>
                            s.contains(WidgetState.hovered) ||
                                    s.contains(WidgetState.focused)
                                ? PcColors.yellow
                                : PcColors.text),
                        side: WidgetStateProperty.resolveWith((s) => BorderSide(
                            color: s.contains(WidgetState.hovered) ||
                                    s.contains(WidgetState.focused)
                                ? PcColors.yellow
                                : PcColors.edge)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('Help',
                        style: TextStyle(
                            fontFamily: kPcUiFont,
                            fontSize: small ? 16 : 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.white)),
                  ]),
                ),
                Expanded(
                  child: Scrollbar(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                          small ? 16 : 22, 2, small ? 16 : 22, 22),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 620),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: _sections(small ? 0 : 32),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}
