# How a release is made and checked

## What a release holds

| File | What |
|---|---|
| `naimer-keyboard-runtime-VERSION.tar.gz` | the decoder (`decoder/` of this repository), the lists beside it ([DATA.md](DATA.md)), `scripts/` and `VERSION` |
| `naimer-keyboard-app.zip` | the app, built from `app/` with `app/build.sh`, signed with the keyboard's own code-signing certificate |
| `manifest.json` | the version, and the model release the runtime uses |
| `SHA256SUMS`, `SHA256SUMS.sig` | the checksums of the three files above, and their signature with the keyboard's release key (`ssh-keygen -Y sign`, namespace `naimer-release`); the public key is `scripts/release-key.pub` |

The model is a release of its own (`llama-3.2-1b-8bit`), its `SHA256SUMS` and `SHA256SUMS.parts` signed with the same key.

To check a release by hand, with its files downloaded into this folder and `naimer-keyboard-app.zip` unzipped:

```
ssh-keygen -Y verify -f scripts/release-key.pub -I naimer -n naimer-release -s SHA256SUMS.sig < SHA256SUMS
shasum -a 256 -c SHA256SUMS
codesign --verify --strict --deep -v "Naimer Keyboard.app"
codesign -d -r- "Naimer Keyboard.app"        # designated => identifier "com.jacknaimer.naimer-keyboard" and certificate leaf = H"dc4417759f1f22f77b36aea9e9d1397eb4ba7cc1"
codesign -dv "Naimer Keyboard.app" 2>&1 | grep flags=   # flags=0x10000(runtime): the hardened runtime
```

## The app's signature

The app is signed with a self-signed certificate of its own (the certificate's common name is "Naimer"), not one from Apple, and is not notarized. Installed by `install.sh` it has no quarantine flag, so macOS runs it, and because its designated requirement names that certificate, the Accessibility permission stays with the app through updates. Downloaded in a browser from the releases page, it would carry the quarantine flag and macOS would refuse to open it; that is why the README installs with `install.sh` only.

## Checks before each release

Each release is checked as below before it is published, by release tools that are not in this repository.

1. **Privacy.** Every file of the repository, of the runtime and of the app (the app's strings too) is scanned for anything personal (names, places, machines, e-mail addresses, private ports) and for words only a development copy would hold; the release's files are checked again with a second, independent scanner of the same kind. The word lists keep none of the lines that scanner reports.
2. **No network in the decoder, no missing names.** The build stops if the decoder imports a networking module or anything that starts a program, or takes from one of its own modules a name that module does not have (an AST pass over the package: `from X import a` at any depth, and `M.a` for every module of the package bound to a name). The search for network code that PRIVACY.md prints is run on every build and must find nothing.
3. **The log.** The build stops unless `Log.swift` is the only file of the app that writes to disk and keeps its guard; that guard is compiled on a Mac from the release's own `Log.swift` and given an app's id, a word with spaces and ordinary counts: only the ordinary counts may reach the log.
4. **What is kept.** Tests of `record.py` and `slipcount.py`: a line with six or more digits is not kept, nor a one-word line anywhere but in a search, a chat or an e-mail, whether finished or not; after 50 lines `slips.json` holds its version and the slip rates, nothing else. And the slip rates learn on the release's own code: 3,000 invented words, 1 in about 24 with one slip read right, must count those slips and leave the multiplier on every slip rate between 0.8 and 1.6.
5. **Signatures.** The app's signature is verified on a Mac (`codesign --verify --strict --deep`, its designated requirement and its hardened runtime), and `SHA256SUMS.sig` with the public key in this repository.
6. **The scripts on their own,** with a stand-in GitHub and the bash that macOS ships, in the form they have in the repository and with every line that only holds while it is private taken out: an install, a download that breaks off and goes on (and one that breaks off every so often, finished run by run), two runs at once, a lock left by a run that is gone, an install that stops halfway, a release not signed with the release key (refused before its large files are downloaded), a release whose decoder fails its check (it is not put in place), a release whose app does not start (the release before is put back), a disk that is full when a release is put in place, a log that rolls over during an update, a decoder left running by an app that is gone, an app that hangs at quit or does not start again, a copy started outside launchd, no login session, an app whose zip holds folders writable by its group and a shell whose umask is 002 or 000 (nothing the scripts put in place, nor the folders above the app and the `naimer-keyboard` link, may be writable by another account of the Mac), a home folder whose name holds `&` or `<`, one whose path holds `+` or `(` (which `pgrep` reads as a pattern), the `naimer-keyboard` command through links and as the person's shell finds it, a terminal under Rosetta, a `~/.curlrc` that makes curl follow redirects, write the response headers into what it saves or print all it does, an exported `CDPATH`, a home folder renamed after the install, a `~/.local/bin` the person cannot write to, `naimer-keyboard logs` with the app's error output, an uninstall whose app cannot be ended, and `install.sh` piped into bash.
7. **Install, commands, update and uninstall,** on a Mac, in a home folder of their own, from this repository's own release files: the installer refuses while another copy of the keyboard runs or the beta is installed (Naimer Keyboard Beta, or an earlier beta under this release's names); an install; every command of [COMMANDS.md](COMMANDS.md), and its command list against `naimer-keyboard help`; the installer run a second time over it; an update from the release before (its files through the GitHub command line tool, as while the repository is private): while the keyboard is on and in use the new release waits, app and decoder together, and once the Mac has had no key press, click or mouse move for 5 minutes the hourly run puts it in place and switches the keyboard on again; `naimer-keyboard update` with the keyboard on (off, update, on); an older release marked newest, which neither the updater nor the installer run again may install; the checks this page prints above, on the release's own files; a release whose `SHA256SUMS` is not signed with the release key, which must be refused with nothing changed; and the uninstall, which must leave no file behind. macOS's `launchctl`, `tccutil`, `defaults`, `open`, `lsappinfo` and `ioreg`, and the app's own program, are stand-ins there that only note how they were called, so nothing is started, loaded or changed outside that folder.
8. **The decoder,** as installed by that test (its Python and packages from their public sources, pinned by hash), on the Mac's GPU: invented sentences typed key by key decode, Return sends what is shown, both Shift gestures answer, the updater's own check (`scripts/check_decoder.py`) reads its line, a Spotlight line is read, text with characters that have no key is answered, the finished lines are learned (`typed.jsonl`, mode 600) and read back after a restart, `slips.json` holds only its version and the slip rates, and nothing is written to the support folder but these and the copies of the lines PRIVACY.md lists (`typed-*.txt`).
