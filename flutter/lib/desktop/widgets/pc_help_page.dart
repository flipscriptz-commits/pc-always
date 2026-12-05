// PC Always help page, opened from the gear menu. Plain-language instructions
// in the home screen's style, with a Back button (Escape also goes back).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/pc_always_widgets.dart';
import 'package:flutter_hbb/desktop/widgets/pc_report.dart';

class PcHelpPage extends StatelessWidget {
  const PcHelpPage({Key? key, required this.onBack}) : super(key: key);
  final VoidCallback onBack;

  static TextStyle get _body => TextStyle(
      fontFamily: kPcUiFont, fontSize: 13.5, height: 1.55, color: PcColors.soft);
  static TextStyle get _bold => TextStyle(fontWeight: FontWeight.w600, color: PcColors.strong);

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

  Widget _section(int n, String title, List<Widget> children, bool last) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: BorderSide(color: PcColors.edge))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: PcColors.accent, shape: BoxShape.circle),
              child: Text('$n',
                  style: TextStyle(
                      fontFamily: kPcUiFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: PcColors.ink)),
            ),
            const SizedBox(width: 10),
            Text(title,
                style: TextStyle(
                    fontFamily: kPcUiFont,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: PcColors.strong)),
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
        'Setup',
        [p('Install PC Always on your home, office or any other PC. Choose a PIN. (The computer must be powered on.)')]
      ],
      [
        'Connect',
        [
          p('Run the PC Always icon on your USB stick from File Explorer. Enter your passcode. Type the code of the PC you want to connect to, then click *Connect*.'),
        ]
      ],
      [
        'The PC code',
        [
          p('On the PC you want to reach, PC Always shows it as *Your code* under *Connect* (also at the top of the gear menu). The person there can read it out, or copy it and send it to you.'),
          p('PCs saved as one-click icons connect without a code.'),
          p('A USB stick has no code: it only connects out. PC Always must be installed on the PC you want to reach.'),
        ]
      ],
      [
        'Windows warning',
        [p('Click *More info*, then *Run anyway*.')]
      ],
      [
        'Lost stick',
        [p('On your home PC: gear menu, then *Paired devices*, then *Forget*.')]
      ],
      [
        'Forgot Passcode',
        [
          p("Click *Forgot Passcode*. The stick resets, and you'll enter your PC PIN to pair again."),
        ]
      ],
      [
        'Forgot PC PIN',
        [
          p('On your home PC: gear menu, then *Change PC PIN*.'),
          p('Changing your PC PIN removes all paired USB sticks. Each stick will need to pair again with the new PIN.'),
        ]
      ],
      [
        "Can't connect?",
        [p('Check the home PC is on and online, and the code is right.')]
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
                // Starts below the window's top strip (logo, minimize, close).
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, kPcCaptionHeight + 2, 18, 6),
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
                                ? PcColors.accent
                                : PcColors.text),
                        side: WidgetStateProperty.resolveWith((s) => BorderSide(
                            color: s.contains(WidgetState.hovered) ||
                                    s.contains(WidgetState.focused)
                                ? PcColors.accent
                                : PcColors.edge)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('Help',
                        style: TextStyle(
                            fontFamily: kPcUiFont,
                            fontSize: small ? 16 : 18,
                            fontWeight: FontWeight.w800,
                            color: PcColors.strong)),
                    const Spacer(),
                    // Opt-in: opens a form showing exactly what would be sent.
                    TextButton.icon(
                      onPressed: () => showPcReportDialog(context),
                      icon: Icon(Icons.flag_outlined,
                          size: 16, color: PcColors.accent),
                      label: Text('Report a problem',
                          style: TextStyle(
                              fontFamily: kPcUiFont,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: PcColors.accent)),
                    ),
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
