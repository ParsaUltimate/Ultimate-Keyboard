# Install

## What it needs

- A Mac with Apple silicon (M1 or later) and macOS 14 or later; 16 GB of memory recommended.
- About 3 GB of free disk space while installing (the model takes 1.3 GB).
- The U.S. or ABC keyboard layout (QWERTY) selected in macOS. U.S. International - PC, with its dead keys, is untested.
- It is for English text: its model, word lists and typing-slip rates are English.
- The Accessibility permission, to read your keys and the text where you type, and to type the words in their place.

## What the installer puts on your Mac

- The app in `~/Applications`, the model and the decoder in `~/Library/Application Support/Naimer Keyboard`, and the `naimer-keyboard` command in `~/.local/bin`.
- Two items in `~/Library/LaunchAgents`, which macOS announces as background items (System Settings > General > Login Items): the app, started at login, and the hourly update check, which macOS may list as bash, the program that runs it.
- If your `~/Applications`, `~/.local` or `~/.local/bin` lets its group or everyone write to it, the installer takes that away (from folders that are yours, not links), so that other accounts on this Mac cannot replace the app or the `naimer-keyboard` command.

Run `./install.sh` again, or open Install Naimer Keyboard again, to check and repair an install.

## Uninstall

```
naimer-keyboard uninstall
```

This removes the app, the model, what it learned, the logs and the settings. If the install stopped before it finished, `./scripts/uninstall.sh` in the folder you cloned does the same.

If you installed with Install Naimer Keyboard and `~/.local/bin` is not on your PATH, run it in Terminal as `~/.local/bin/naimer-keyboard uninstall`.
