This is a Blood package (`package.blood` + `.blood` files).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).
Lay out what you changed with `python3 tools/format.py FILES`. Never lay out `packages/psychoscript`, which is someone else's source.
The folders in `src/` have an order, which is in the README under Files: a file may use the folders before its own, never those after.
File names are unique in all of `src/`: the site lays every file in one folder.
Before changing how anything looks, read `DESIGN.md`: the tokens, the parts, and when to use which.
