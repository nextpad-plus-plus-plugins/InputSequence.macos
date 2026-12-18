# Input Sequence for Nextpad++ (macOS)

Numbers every selection or caret from a one-line pattern, previewing the
result live in the document. macOS port of
[dasu88/NPPInputSequence](https://github.com/dasu88/NPPInputSequence) v1.5.3,
itself inspired by [vscode-input-sequence](https://github.com/tomoki1207/vscode-input-sequence).

## Using it

1. Make several selections or carets (for example a column selection with
   Shift+Option+arrow keys).
2. **Plugins > Input Sequence > Input Sequence…** (Ctrl+Option+0).
3. Type a pattern; every selection is rewritten as you type. **Apply**
   (Return) keeps it as one undo step, **Cancel** (Escape) restores the text.

Pattern: `<start> <operator> <step> : <digits> : <radix>`

| pattern | result |
|---|---|
| `0+1` | 0, 1, 2, ... |
| `10-2` | 10, 8, 6, ... |
| `001+5` | 001, 006, 011, ... (width from the leading zeros) |
| `5+1:4` | 0005, 0006, ... |
| `5+1:4:16` | 0005 ... 0009, 000A (any radix 2-36) |
| `A+1` | A, B, C, ... (letters; Z+1 gives BA, as upstream) |
| `'id-'1+1` | id-1, id-2, ... (quoted text is kept as is) |

Numbers follow the order the selections were made. While the window is open
the editor ignores clicks and typing but can be scrolled, as on Windows.

## Differences from Windows

- English labels (the Windows UI is Traditional Chinese).
- Ctrl+Option+0 instead of Ctrl+Alt+0: the host wires plugin shortcuts with Cmd or Ctrl.
- On a read-only document the command beeps instead of opening a window that cannot preview.

## Build and test

```
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build
cmake --install build          # ~/Library/Application Support/Nextpad++/plugins/InputSequence
tests/run_tests.sh             # the parser against the original (needs the Windows source)
```

## Licence

MIT (see LICENSE). The Notepad++ plugin's author, dasu88, licensed it under
the licence of the upstream VS Code extension, vscode-input-sequence (MIT).
