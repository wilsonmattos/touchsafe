# Contributing

Bug fixes and ideas are welcome. For anything larger than a small fix, open an issue first so nobody builds something that does not fit.

1. Fork the project and make one focused change on a branch of its own.
2. Run the checks for what you changed. Each one is explained in [TESTING.md](TESTING.md), and the [README](README.md#build-it-yourself) says what they need.
   - A change in `Core/` or `Tests/`: `bash test.sh`, or only the tests with one number, such as `bash test.sh T-65`.
   - Any change: `bash check.sh`, or only the checks that concern it, such as `bash check.sh layers red dashes`.
   - A change in `Mac/` or in a file of `App/` that `Mac/shared.txt` names: `bash Mac/test.sh`.
   - A change to a screen of the iPhone or iPad: `bash iOS/sim.sh test` with the names of the tests that concern it, and a look at it with `bash iOS/sim.sh shot <scenario> <screen>`, also with `dark` and `big`.
   - A change to how devices combine their changes, the Trash or erasing: also `bash random.sh 100000`.
3. Add a test for changes to the vault, pictures, reading, sync, the Trash, backups or the clipboard. Tests for the logic go in `Tests/` and run on a Mac without a phone. Tests that touch the screen go in `iOS/UITests/` or `Tests/Mac/`. A test's name starts with the number of what it proves, like its neighbors, such as `T-65` for reading pictures.
4. Open a pull request against `main`. Changes reach `main` only by pull request, also the maintainer's. GitHub runs the tests by itself, and the maintainer decides what goes in.

Please keep to these rules, which protect the people using the app:

- **Invented data only.** Never put a real card number, code, name, address or a picture of a real document into an issue, a pull request, a test or a screenshot. The simulator and the tests have invented cards; use those, or make up new ones that cannot be real, such as a card number whose check digit does not fit.
- **No test reaches the real world.** Tests run in a scratch home folder of their own and never touch the real Keychain, iCloud, Face ID, Touch ID, clipboard or network, and never put a window on the screen. Keep it that way.
- **No third-party packages, analytics or network requests.** TouchSafe opens no connection of its own, and iCloud is its only way out. The one exception is Sparkle, which updates released copies of the Mac app: one version with a fixed checksum, downloaded only by `Design/updates.sh` for the signed build, and asking only GitHub for the signed list of updates. `check.sh` refuses any other package or way to the network. Discuss anything else in an issue first.
- **`Mac/Updates.swift` is the only file that uses Sparkle,** and only inside `#if UPDATER`, which only the signed build sets. Everything else must work without it, as it does in a copy built from source.
- **One body of logic.** Everything that decides what is true, such as the vault, pictures, reading, sync and the Trash, is in `Core/` and has no screen code in it. The iPhone, iPad and Mac share it. Screens are in `App/` and `Mac/` and reach the vault only through `AppModel`.
- **Changes to encryption, file formats, Face ID, Touch ID or sync** need a clear reason, must still open existing vaults, files and backups, and must keep to [Design/PHOTOS.md](Design/PHOTOS.md). Change that document in the same pull request.
- **Never log a value.** A plain sentence may be logged. Anything that could carry a number, a name or a picture may not.
- **Words** in the app are short, plain American English, without em dashes. No red anywhere in the app: some people cannot read red on a dark background or black on red. Use the colors in `App/Theme.swift`.
- **Large targets.** On the iPhone and iPad everything that can be touched is at least 52 points on its smaller side, and every screen works at the largest text size.
- If a change shows on a screen, keep the README and its pictures in `docs/screenshots/` in step. Pictures come from `iOS/sim.sh shot` and `Mac/test.sh pictures`, with invented cards only.

## Making a release

Only the maintainer can do this. It needs Rapid Crush, Inc.'s certificates, provisioning profiles, App Store Connect key and the update key of the Mac app, which live in the Keychain of one Mac and in `signing/`, which is not in git. The first lines of `iOS/archive.sh`, `Mac/archive.sh`, `Design/dmg.sh` and `Design/updates.sh` say what each needs.

```bash
bash iOS/archive.sh                     # a signed iPhone and iPad build, checked, nothing sent
bash iOS/archive.sh upload <name>       # sends that build to TestFlight, such as 1.5.0-2026121902
bash Mac/archive.sh                     # the signed and notarized Mac disk image and its appcast.xml
bash iOS/archive.sh version             # the version, the next build number and the commit
```

`bash Mac/archive.sh` leaves `TouchSafe-<version>.dmg` and `appcast.xml` in `dist/mac/<version>/`. **Attach both to the release `v<version>` before publishing it.** Installed copies read `appcast.xml` from the latest release, so a release without it stops updates for everyone until it is added. Do not edit either file, because both are signed. If only the last step failed, make the list again with `bash Design/updates.sh appcast signing/updates.txt dist/mac/<version>/TouchSafe-<version>.dmg`. The update key never leaves the Keychain: it reaches Sparkle's tools only through standard input. If it is lost, every installed copy has to be updated once by hand.

The version, such as 1.5.0, is set by hand in the Xcode project (`MARKETING_VERSION`, Debug and Release) and changes only for a new release. The build number is the day of the build in New York time and a serial, such as 2026121902 for the second signed build of December 19, 2026: always higher than the one before, as Apple requires. `number.sh` makes it and writes each signed build into `dist/builds.txt`, so the iPhone, iPad and Mac apps built from one commit carry the same version and build number, and each app's Info.plist names the commit (`TouchSafeCommit`). The app shows both in Settings, such as Version 1.5.0 (2026121902). A Mac disk image of a version that exists is made again only with `bash Mac/archive.sh --replace`. Every build is made from a clean, committed tree.

By contributing you agree that your work is shared under the project's [MIT license](LICENSE). Security problems go through [SECURITY.md](SECURITY.md), not a pull request.
