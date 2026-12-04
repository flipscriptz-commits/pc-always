# Working rules

These apply to every change on this repo, including work done by Claude Code.

1. **One push per round.** Batch all fixes. Never push twice to fix your own mistake without telling the owner first.
2. **Before every commit**, run the Dart analyzer, all tests and the Rust compile, and report the results:
   - `cd flutter && flutter analyze <changed files>`
   - `cd flutter && flutter test`
   - `cargo check --features flutter` (repo root)
3. **MSI/installer changes:** validate locally if possible (WiX build plus ICE validation) before pushing. If you can't, say so first.
4. **DECISIONS.md** records every change asked for, every removal and every approved wording. Check it before each round and tick items off.
5. **REGRESSION.md** is the regression checklist. Before asking for approval to push, list which items the changes could affect and how each was checked.
6. **Before a push**, show a diff summary: files changed, and anything outside the requested fixes. No drive-by edits.
7. **Never push without the owner's OK.** Never merge to master.
