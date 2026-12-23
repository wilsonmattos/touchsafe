# Security

TouchSafe keeps people's card numbers, security codes and pictures of their identity documents, so please report weaknesses privately.

**Use [Report a vulnerability](https://github.com/wilsonmattos/touchsafe/security/advisories/new).** Do not open a public issue or pull request first. Describe what an attacker could do, which device and version, and the steps to reproduce it with invented cards. Never send real card numbers, codes, pictures of real documents, backup files or passwords. The project's tests and the simulator have invented cards built in, see [README](README.md#build-it-yourself).

Fixes go into the latest version only. TouchSafe has not had an independent security audit. This is a small free project with no bug bounty, and you will be credited if you want to be.

The design and its known limits are in the [README](README.md#security-decisions) and in [Design/PHOTOS.md](Design/PHOTOS.md).

## In scope

These are very much in scope, on the iPhone, the iPad and the Mac:

- **A way around Face ID or Touch ID.** Opening the vault, or reading a number, a code or a picture, without the face or finger of the owner. That includes the device passcode opening the vault, getting past the check that asks for the Recovery Key or the Access PIN after the enrolled faces or fingers changed, and the Access PIN opening the vault without its try limit, or on another device.
- **Secrets or pictures that can be read where they should be sealed.** On the device: the vault file, the files of pictures and other files, the app's temporary folder, anything else the app writes. The one copy in the clear on purpose is the decrypted copy of a file that Apple's viewer or the share sheet needs: one that is still there after they end, or after a lock, unlock or start, is a bug. In iCloud: a device's file, the picture files and the daily backups. A picture that ends up unencrypted anywhere TouchSafe wrote it is a bug, and so is one in the photo library that nobody sent there from the system's share menu.
- **The backup and export file format.** A way to read an exported `.touchsafe` file, a device file or a daily backup without its File Password or Recovery Key, to change one without being noticed, or to make an import change items that were already there.
- **Sharing with a person.** A way to open a `.touchsafe-share` file on a device it was not sealed for, after its 24 hours and slack (5 minutes for a share from 1.6.2 or earlier), or a second time on the same person's devices; a changed share or card that is accepted; a person added to People without their card being scanned nearby or checked with the 6 words; a share that adds its sender to People; the app's own copy of a share or a card file that is still there after it was sent, after 5 minutes or after a lock (one saved with Save as File… on the Mac is the person's own); a PIN, a Social Security number, the notes, or a picture or file of a Social Security card that goes along without being ticked or without Face ID or Touch ID; a sharing key that leaves the Secure Enclave or reaches iCloud; or a share that changes or replaces an item that was already there.
- **The clipboard.** A copied value or picture that stays on the clipboard of the device that copied it after 30 seconds, or a copy that is missing the marks that ask clipboard managers not to record it.
- **The cover.** Card numbers, codes or pictures visible in the app switcher, in a screen recording or on a mirrored screen.
- **Sync that loses or brings back.** A picture or item that is erased although nobody deleted it, or one that comes back after Delete for Good, through anything another device or a file in iCloud can do.
- **A replaced Recovery Key that still counts.** A key that **Change Recovery Key** or **Start Over in iCloud** replaced, and that connects a device all the same, typed or from iCloud Keychain, once iCloud has brought the files that say so. Versions before 1.6.4 could do that.

- **Updates of the Mac app.** See below.

Out of scope: software that already runs as you on an unlocked device, such as malware, someone who has both your Recovery Key and your iCloud files, someone who knows your Access PIN, what an app does with a picture after you shared it with that app, and what a person does with an item you shared with them.

## Updates of the Mac app

Released copies of the Mac app update themselves from the releases on GitHub, with the open source framework Sparkle, the only third-party code in TouchSafe. An update is installed only if both the list of updates (`appcast.xml`) and the disk image are signed with the project's own update key, an Ed25519 key whose public half is inside the app. That key is not on GitHub, and it is not the key of any other project. A way to make TouchSafe install something else, to learn more from its requests than the internet address they come from, or to keep people from hearing of an update is in scope. Copies built from source have no updater, and the iPhone and iPad app has none.

A weakness in Sparkle itself is best reported to [its project](https://github.com/sparkle-project/Sparkle/security), and please tell us too.

## Face ID, Touch ID and the key

Each device keeps its own vault, encrypted with a key that comes from a private key in that device's Secure Enclave. That private key opens only for an enrolled face or finger. The passcode does not open it, and neither does an Apple Watch. The vault cannot be moved to another device and is left out of device backups. iCloud gets only files that are encrypted with the Recovery Key, and pictures that are sealed with keys of their own.

**The Access PIN.** An optional PIN of 6 digits or more opens the vault when Face ID or Touch ID cannot. The vault key is sealed to a second private key in the same Secure Enclave, which works only with that PIN and only while the device has a passcode. So each guess has to go through that device's chip, and a copied vault file or Keychain cannot be guessed elsewhere. The app counts each try in the device's own Keychain before the chip sees it: waits after 5 wrong tries, and the PIN turned off after 10 until Face ID or Touch ID opens the vault (after the faces or fingers changed, the Recovery Key opens it too). The chip itself does not count, so this limit holds against a person at the lock screen, not against software that already runs as you. The PIN and its length are never stored.

**When the faces or fingers change.** The key opens for every face or finger that is set up on the device, so someone who knows the passcode could add their own. TouchSafe therefore remembers which ones it trusts and asks for the Recovery Key, or the Access PIN if one is set, when they change. The PIN may stand in for the Recovery Key because it opens the vault by itself after Face ID or Touch ID said no anyway. Without iCloud there is no Recovery Key, and the app waits one hour, also for the PIN. Please know its limits:

- This check is in the app. It is not part of the key.
- Without iCloud it only delays: one hour after the change, TouchSafe trusts the new face or finger. Someone who knows the passcode and keeps the device for that hour gets in.
- While TouchSafe is open, a face or finger added in the meantime passes Face ID or Touch ID, but TouchSafe refuses it for showing, copying, exporting or changing anything until it was locked and opened again.
- The faces and fingers that are set up when TouchSafe is first used are trusted. It cannot know about one that was added before.
- Whoever can read the Recovery Key passes the check, and so does whoever knows the Access PIN. So do not keep the key only in a password manager that opens with the same face, and do not give the PIN away.

## Deleted items

A deleted item stays in TouchSafe's own Trash for 30 days, with its pictures, so it can be put back. It is encrypted like everything else. After the 30 days, or after **Delete for Good**, the item's words and the keys of its pictures are erased from this device the next time TouchSafe is opened there. Delete for Good also erases the picture files on this device and in iCloud, and takes the item out of this device's daily backups.

Encrypted copies can remain in these places:

| Place | Until |
| --- | --- |
| The files of another connected device | TouchSafe is opened there |
| The daily backups of another device | That device is opened |
| A device with iCloud turned off that still has the item | You delete it there too |
| Exported backups | You delete them |
| A vault that was set aside with **Start Again** | You delete its folder. TouchSafe never opens it again |

Pictures of an item whose 30 days ran out stay in iCloud without their keys until every known device has heard of the deletion, so nobody can open them there.

Signed copies come from Rapid Crush, Inc. (Apple team J946N9KNJQ): the iPhone and iPad app through TestFlight, and the Mac disk image from this project's [releases](https://github.com/wilsonmattos/touchsafe/releases).
