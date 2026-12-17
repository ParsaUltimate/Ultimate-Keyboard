# Naimer Keyboard

Type with ten keys. Your fingers stay on the home row, each key stands for its whole column, and a language model running on your Mac works out which words you meant.

<img src="docs/demo.gif" width="500" alt="Typing a sentence with ten keys">

```
ghd ajkdk gflsh fls jjj;s lfdf ghd laah dlg
↓
the quick brown fox jumps over the lazy dog
```

It is for English text, on a Mac with Apple silicon and macOS 14 or later: see [Install](#install).

## How to type

- **Double-tap the right Option key** to switch the keyboard on or off. An **N** shows in the menu bar while it is on; when it is off, your keyboard works as normal.
- Type each letter with the home-row key under its column.

  | Key | a | s | d | f | g | h | j | k | l | ; |
  |---|---|---|---|---|---|---|---|---|---|---|
  | Letters | q a z | w s x | e d c | r f v | t g b | y h n | u j m | i k , | o l . | p ; / ' |

- Recent words can still change as you type on.
- If a word is wrong, press **both Shift keys** and let go at once: left one first for the next reading of the last word, right one first for the next reading of the whole line.
- To type a letter exactly, press its own key (`e` for e).
- Space, Return, Backspace, digits and the other signs work as normal.

## Privacy

Nothing you type leaves your Mac ([details](#privacy-details)).

## Install

You need a Mac with Apple silicon (M1 or later), macOS 14 or later, the U.S. or ABC keyboard layout and about 3 GB of free disk space ([details](#what-it-needs)).


1. In Terminal, run:

   ```
   git clone https://github.com/jackn11/naimer-keyboard.git
   cd naimer-keyboard
   ./install.sh
   ```

   If macOS offers to install the command line developer tools, accept, and run the commands again. Its window can open behind Terminal, with only an icon in the Dock.
2. The installer opens System Settings. Turn on **Naimer Keyboard** in the list.
   - The page is Privacy & Security > Accessibility. It may be called Device Control and Data Access instead.
   - macOS may also show its own message that Naimer Keyboard "would like to control this Mac and access your data". It can open behind System Settings, and it can stay open after you turn the switch on.
3. Double-tap the right Option key. The menu bar shows **N…** while the model loads, then **N**.

## Details

### Typing

- Shift gives a capital; on `;` it gives `P`, `:`, `?` or `"`.
- To type a letter exactly, you can also hold its home-row key for a moment (`d` for d).
- Press both Shift keys again for the reading after that. To go back, keep the Shift key you pressed first down and tap the other one twice quickly. Words you have already corrected stay as they are.
- To change an earlier word, **hold both Shift keys and type that word's keys again**: it changes to its next reading when you let go, or at Space or Return. Escape, before that, leaves it as it was. It reaches back about 100 characters (400 in a terminal app).
- The keyboard is off after every login until you double-tap. Without a right Option key (or with it remapped, by Karabiner for example), use `naimer-keyboard on` and `naimer-keyboard off`.
- The model loads when you first switch the keyboard on after an install, a login or an update: 2 to 7 seconds on an M5 Max and 7 to 8 seconds on an M2 in the tests, longer on an older Mac. After that, switching off and on is immediate.

### What it needs

- A Mac with Apple silicon (M1 or later) and macOS 14 or later; 16 GB of memory recommended.
- About 3 GB of free disk space while installing (the model takes 1.3 GB).
- The U.S. or ABC keyboard layout (QWERTY) selected in macOS. U.S. International - PC, with its dead keys, is untested.
- It is for English text: its model, word lists and typing-slip rates are English.
- The Accessibility permission, to read your keys and the text where you type, and to type the words in their place.

### Accuracy and speed

On 600 messages it was never tuned on (300 sentences from the Aalto typing study and 300 Reddit comments, replayed key by key with slips real people made on ordinary keyboards), 28 of 1,000 words were wrong on screen just after their space. 470 of the 600 messages were fully right with a short pause before Return, 463 with Return pressed straight away.

Measured: on an M5 Max 95% of keys show within 23 ms, on an M2 95% within 89 ms. Not measured on an M1 but calculated, slowing the M5 Max down to an M1's speed: 95% within about 0.12 s.

### Commands

The `naimer-keyboard` command is in `~/.local/bin` (add that folder to your PATH, or type `~/.local/bin/naimer-keyboard`):

```
naimer-keyboard status                   on or off, version, permission, layout, learning, updates, text on screen
naimer-keyboard on | off                 switch the keyboard on or off (or double-tap the right Option key)
naimer-keyboard update                   install the newest release now (the keyboard goes off and on again by itself)
naimer-keyboard updates on | off         install new releases by itself (on by default)
naimer-keyboard learning show            what it learned from your typing: how many lines, the newest ones, where the slip rates are
naimer-keyboard learning on | off        learn from your typing, or stop it and use nothing kept (on by default)
naimer-keyboard learning delete          delete everything it learned from your typing
naimer-keyboard screen-text on | off     read, or stop reading, the text shown above the box you type in (on by default)
naimer-keyboard layout qwerty | norman   the layout your fingers type on (QWERTY by default)
naimer-keyboard logs                     where the logs are, and their newest lines
naimer-keyboard quit                     quit it until your next login and free the memory its model uses
naimer-keyboard uninstall                remove the keyboard and everything it kept
```

### Updates

The keyboard updates itself, unless you run `naimer-keyboard updates off`. About once a day it checks this repository for a new release and installs it without asking: only a release with a higher version, and only when its signature matches the key that came with your copy. `naimer-keyboard update` installs the newest release at once.

While you are typing with the keyboard on, a new release waits until the keyboard is off or the Mac has had no key press, click or mouse move for 5 minutes (checked every hour); the keyboard is then switched on again by itself.

### Privacy details

Nothing you type leaves your Mac. There is no account and no usage statistics.

- **Read while it is on, kept in memory only:** the keys you type, the text around the cursor, and up to about 1,500 characters of text shown above it in the same window; in a terminal app ([PRIVACY.md](PRIVACY.md) names them), only the keys. `naimer-keyboard screen-text off` stops it reading the text above.
- **Kept on your Mac, as plain text that any program you run can read:** the lines you finish with Return, which it learns your writing from, and how often you slip on each key. Never a line with six or more digits, nor one from a private window of Firefox or Chrome, and a one-word line only from a search or an address bar, a chat or an e-mail. `naimer-keyboard learning off` stops it, `naimer-keyboard learning delete` deletes them.
- **Never read or learned:** password fields, the lock screen, macOS's password windows, the password managers, authenticators and wallets named in [PRIVACY.md](PRIVACY.md), and the passwords a terminal on this Mac asks for (sudo, ssh, git, passwd): there your keys pass through untouched.
- **Switch the keyboard off** for a password that another machine asks for through ssh (its sudo, for example), before typing a password or a wallet's recovery words anywhere they are not hidden, and in private windows of any browser other than Firefox and Google Chrome (such as Safari, Edge, Brave, Arc, Vivaldi, Opera, Chromium, Chrome's Beta, Dev and Canary, or Firefox's forks), whose lines are learned.
- **Network:** only GitHub (`github.com` and its download server `release-assets.githubusercontent.com`: the update check, the release files and uv) and, at install and when an update needs them, Python from Astral's `releases.astral.sh` (from GitHub when that does not answer) and the Python packages from `pypi.org` and `files.pythonhosted.org`.

[PRIVACY.md](PRIVACY.md) has the details, how to check them and how to delete what is kept.

### Problems

- **Nothing happens when I type:** check `naimer-keyboard status`: the keyboard must be on and Accessibility allowed. The keyboard layout selected in macOS (its input menu) must be U.S. or ABC: with AZERTY, QWERTZ or another layout whose letters are elsewhere, it lets keys through (`naimer-keyboard status` shows the layout your fingers type on, not this one). macOS hides the keys from it in password fields and wherever Secure Keyboard Entry is on (a terminal setting).
- **The first words are slow:** the model is still loading.
- **Programs that take single keys as commands** look like typing to it: in a terminal (vim, less, top), on web pages (YouTube, GitHub), in games, a remote desktop or a virtual machine. Switch the keyboard off for them.
- **Programs that type for you** (a text expander, dictation that types its words, a password manager's auto-type) are read like your own keys, so their text can come out changed. Have them paste instead, or switch the keyboard off for them.
- **After macOS Dictation** has put text in a field, click there once before you go on typing: the keyboard does not see dictated text, so a correction of an earlier word could land in it.
- **A correction misses:** apps that change your text while you type (Word's AutoCorrect and Excel's AutoComplete, emoji codes, Markdown in Slack, Notion or Discord) can make a later correction miss. In Thunderbird the keyboard works in the compose window of an English Thunderbird only.
- **A banner says "Naimer Keyboard is off: its model did not load":** switch it on again; if it comes back, run `./install.sh` from the clone again, which checks it and says what to do.
- **"Naimer Keyboard is off: it no longer has the Accessibility permission":** turn Naimer Keyboard on again in System Settings > Privacy & Security > Accessibility (or Device Control and Data Access), then double-tap the right Option key.
- **Reporting a problem:** open an issue in this repository. `naimer-keyboard logs` shows the logs: `app.log` holds counts, timings and release names, never text you typed; `update.log` the updater's messages, which in an error name paths of the keyboard's own files, with your account's name in them; `app-errors.log`, shown when it is not empty, holds error output from macOS and Swift, after a crash for example, so look it over before sending it to anyone.

### What the installer puts on your Mac

- The app in `~/Applications`, the model and the decoder in `~/Library/Application Support/Naimer Keyboard`, and the `naimer-keyboard` command in `~/.local/bin`.
- Two items in `~/Library/LaunchAgents`, which macOS announces as background items (System Settings > General > Login Items): the app, started at login, and the hourly update check, which macOS may list as bash, the program that runs it.
- If your `~/Applications`, `~/.local` or `~/.local/bin` lets its group or everyone write to it, the installer takes that away (from folders that are yours, not links), so that other accounts on this Mac cannot replace the app or the `naimer-keyboard` command.

Run `./install.sh` again to check and repair an install.

### Uninstall

```
naimer-keyboard uninstall
```

This removes the app, the model, what it learned, the logs and the settings. If the install stopped before it finished, `./scripts/uninstall.sh` in the folder you cloned does the same.

## For developers

`app/` holds the Mac app's Swift sources and `app/build.sh`; `decoder/` holds the decoder's Python. The release files are built from them ([docs/TESTING.md](docs/TESTING.md) says how each release is made and checked), and [docs/HOW_IT_WORKS.md](docs/HOW_IT_WORKS.md) explains how the keyboard works.

## Built with Llama

The keyboard's language model is Meta's Llama 3.2 1B, converted to 8 bits so that it runs on your Mac; nothing was trained on top of it. Llama 3.2 is licensed under the Llama 3.2 Community License, Copyright © Meta Platforms, Inc. All Rights Reserved. Its license (`LICENSE`) and notice (`NOTICE`) are installed beside it, and its use is subject to Meta's [acceptable use policy](https://www.llama.com/llama3_2/use-policy).

Beside the model, the keyboard uses lists made from public data: website addresses, word frequencies, misspellings, a dictionary and typing-slip rates. Their sources and licences are in [THIRD_PARTY.md](THIRD_PARTY.md).

## License

Naimer Keyboard's code is under the [PolyForm Noncommercial License 1.0.0](LICENSE): you may use, change and share it for any non-commercial purpose. Required Notice: Copyright Jack Naimer. The model and the lists keep their own licences, listed in [THIRD_PARTY.md](THIRD_PARTY.md); the typing-slip rates' source, the 136M Keystrokes data set, is for non-commercial use only.
