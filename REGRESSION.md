# Regression checklist

Run on the installed CI build (both PCs where noted) before a release, and list the items a change could affect before asking to push (see WORKFLOW.md).

| # | Check | How |
|---|-------|-----|
| 1 | Service name | `sc query PCAlways` shows display name "PC Always". |
| 2 | Stop / Start | `sc stop PCAlways`, `sc start PCAlways`; the app reconnects and keeps its code. |
| 3 | Crash restart | `sc qfailure PCAlways` shows restart actions (5 s / 5 s / 30 s, reset 1 day). Kill the service process; it comes back. |
| 4 | Guest-to-main | Guest PC connects to the main PC with its code; no "identity changed" message, also after a main-PC service restart and reboot. |
| 5 | Window-returns | After a session ends, the home window comes back in place without taking focus or moving other windows. |
| 6 | Upgrade keeps data | Install an **older** build, set PIN/favorites/pairings, then install the new build (an upgrade, not a repair). Code, PIN, favorites and pairings are kept. |
| 7 | Tray Quit | Tray menu "Quit" closes the app; the PCAlways service keeps running. |
| 8 | Gear single-click | One click on the gear opens the menu, at every window size. |
| 9 | Narrow-window resize | Drag the home window from wide to narrowest and back: gear, code field and Connect stay visible; window stays inside the screen's work area. |
| 10 | Full-screen strip | In a session window (full screen or not), pointing at the top edge shows "Exit full screen" and "Disconnect"; both work. Esc still goes to the remote PC. |
| 11 | EXE over an older install | With an **older** build installed and a PIN set, run the new single-file EXE: no "Choose a PC PIN" screen; the home page shows "Click to upgrade"; after upgrading, the old PIN still works. |
