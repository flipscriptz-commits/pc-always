# PC Always — project notes for Claude Code

## What it is
Plug-and-play USB remote access for Windows, sold under Pro Netwerx LLC. Pair a USB stick with your home PC using a code, plug it in anywhere, enter the code, click Connect, and your home desktop appears. Supports dual monitors, sound, printing, file transfer. Runs portable from the USB stick; also has MSI/EXE installers.

## Stack
- Fork of RustDesk, Flutter UI: github.com/flipscriptz-commits/pc-always
- Relay: own RustDesk server on Vultr; Linux VPS planned for accounts
- Windows-only GitHub Actions builds

## Brand
- Name PC ALWAYS; Poppins/Inter/JetBrains Mono; near-black and yellow
- No slogan on screen. Tagline: "Connect to your PC from anywhere."

## Home screen (approved)
- Full size: logo bottom-right at 1.5x, code field ("Enter code") and yellow Connect button centred, centred title bar, this PC's code shown
- One layout only (compact and bar layouts removed): the window stops shrinking at a minimum size measured from the real content, so nothing is ever cut off, hidden or moved
- Favorites always shown at full width, never hidden
- Gear menu: Share this PC, Recent & saved PCs, Help page

## Must-haves before selling
- Code signing (no Windows warnings)
- Honest Pro Netwerx privacy policy

## Working rules
- Don't commit or push without my OK; show me a preview first for UI changes
- Keep replies short and plain; skip explanations unless I ask
- Don't change the approved design unless asked

## Next
- Test the latest build on both PCs (service auto-start, installer launches app only after Finish)
- Then selectable colour skins
- Later: multiple PCs per user, real accounts
