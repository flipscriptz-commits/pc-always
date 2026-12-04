# Decisions

Everything the owner has asked for, removed or approved. Check before each round; tick items when done and verified.

## Standing
- [x] Brand: PC ALWAYS; Poppins/Inter/JetBrains Mono; no slogan on screen. Tagline "Connect to your PC from anywhere."
- [x] Approved home screen layout (see CLAUDE.md). Don't change the design unless asked.
- [ ] Code signing (no Windows warnings) before selling.
- [ ] Honest Pro Netwerx privacy policy before selling.

## Round: identity and service (commits 26cfe25, 21a9ca5)
- [x] The PC keeps its identity across service restarts and reboots (no "This home PC's identity changed").
- [x] Service recovery: restart on failure 5 s / 5 s / 30 s; failures to set it are logged. MSI sets restart actions as a backup (util:ServiceConfig).
- [x] Whole PC code box is clickable; "(remote computer)" no longer blocks clicks.
- [x] Responsive layout: gear and Favorites stay anchored.
- [x] Tray "Quit": closes the app, leaves the PCAlways service running.
- [ ] Dead clicks on the guest PC: keep on the list, don't guess.

## Round: build 27 fixes (uncommitted)
- [x] Narrow window: gear visible at every size; Favorites always in the gear menu. (Superseded below: Favorites never hide; the window stops shrinking first.)
- [x] Window clamping: window size and saved position fit the work area of the monitor it opens on, for any resolution, aspect ratio, scaling and multi-monitor setup.
- [x] Full-size layout fix: the home screen fills large and maximised windows (it was stuck small in the top-left).
- [x] Full-screen strip: top-edge hover bar with "Exit full screen" and "Disconnect" in every session window. Esc does **not** leave full screen.
- [x] Home window returns without activating (no bring-to-front, no focus change).
- [x] Allowed connections: connection window starts in the taskbar, never shows or takes focus. Only approval requests come forward.
- [x] Removed: **Animated background** option (saved setting ignored; background always animates).
- [x] Removed: **Always on top** option (saved setting ignored).
- [x] Removed: **Finish setup** (menu item, button and title-bar centre).
- [x] Title bar uses the skin's darker colour (#030C1E on Electric Blue).
- [x] Approved help text for "Where to find the PC code", verbatim:

  > **Where do I find the PC code?**
  > On the PC you want to reach, PC Always shows it as "Your code" under Connect. The person there can read it out, or copy it and send it to you.
  >
  > **Is there another way to get it?**
  > Yes. On that PC: gear menu > "This PC's code" (at the top).
  >
  > **What's my home PC's code?**
  > It's the start of your recovery code.
  >
  > **Do I have to type a code every time?**
  > No. PCs saved under Favorites connect with one click.
  >
  > **Why doesn't my USB stick have a code?**
  > A stick only connects out. PC Always must be installed on the PC you want to reach.

  (Corrected: the gear-menu item is "This PC's code", at the top of the menu, not "Share this PC with someone you trust".)
- [ ] Reruns on the CI build: window-returns, upgrade-keeps-data (from an older build), guest-to-main, tray Quit.

## Round: build 27 fixes, part 2 (uncommitted)
- [x] Removed: **Stick-only mode**, completely: the gear-menu item, its dialog, the guest's "Only paired USB sticks" message, every text mentioning it, and the service rule. Every home PC now accepts the PC PIN and paired devices (sticks and computers). Any saved on/off setting is ignored.
- [x] With it went the rest of the **Finish setup** screens (they lived in the Stick-only dialog) and the greyed-out "Share this PC" note ("Turn off Stick-only mode…"). Sharing is always available.
- [x] Help text corrected to gear menu > "This PC's code" (see above).
- [x] ~~Small, short window: status shows the dot only, message on hover.~~ Superseded: the small, short layout is removed (see the resize rule below).
- [x] Version bumped 0.4.0 → 0.4.1 so the next build installs as an upgrade over build 27 (0.4.0.27), not a Repair.

## Round: resize rule (uncommitted)
- [x] **Rule:** nothing on any window may hide, collapse, get cut off or move out of place at any size the user can drag to. The window stops shrinking at the size its content really needs.
- [x] **One home layout.** Removed the compact layout (below 640×400) and the one-row bar layout (below ~260 tall). The first launch opens at the measured minimum, centred (it used to open as the small bar).
- [x] **Removed the Favorites hide rule** (hid below ~716px). Favorites are always shown at full width (240px).
- [x] **Home minimum measured from the real content**, never a fixed number: the code column (field, Connect, this PC's code), Favorites (grows with each favorite), any prompt card that shows, the key art at its own minimum, and the **longest status line** ("Service not running" + "Start service" + "Not encrypted", laid out offstage to measure it). About 908×346 at 100% scaling on this PC.
- [x] **While shown, overlays keep room for all their content:** the Choose a PC PIN screen and the gear menu (window grows to fit them; the minimum drops back when they close).
- [x] **Settings** (a tab in the main window): the window keeps room for every settings tab and a full-width card. Long settings pages still scroll, as before.
- [x] **Session windows** (remote desktop, camera): new native minimum (Windows runner) set from the open toolbar's measured size plus the tab bar.
- [x] **Any screen and scaling:** minimums are in logical pixels and converted with each window's own DPI; if a minimum is larger than the monitor's work area, the screen wins and the window is fitted to it.
- [ ] Not covered yet: file transfer, terminal and port-forward windows; the USB stick unlock screen; the Help page (a long document that scrolls).

## Round: build 28 bug, EXE over an older install (uncommitted)
- [x] Bug: the single-file EXE run over build 27 opened "Choose a PC PIN" and saving failed. The EXE runs an unpacked copy from AppData; the service only answers its own installed exe, so the copy read "no PIN" and could not save. The PIN was never lost (the MSI build still has it).
- [x] Fix: the PIN screen only shows in the installed app, and not when the install is older than this copy. The copy opens the home page, where "Click to upgrade" installs it. Test: pc_pin_setup_test.dart. Checklist item 11 added.

## Later
- Selectable colour skins.
- Multiple PCs per user, real accounts.
