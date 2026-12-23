# Verification guide

How TouchSafe is checked: what runs by itself on a Mac, what GitHub runs for every pull request, and what only a real iPhone, iPad or Mac can show. Everything here uses invented cards. Never use a real card, a real document or your own vault for a test.

## On a Mac, by itself

Each of these scripts finds Xcode in `/Applications/Xcode.app`, or the one that `DEVELOPER_DIR` names. None of them signs anything, asks for Face ID or Touch ID, uses the network, or puts a window on the screen.

### The logic: `bash test.sh`

Compiles everything in `Core/` with the tests in `Tests/` into one program and runs it on the Mac, without a phone or a simulator. More than 300 tests cover the vault file and saving, pictures and their sealing, files and their sealing in pieces, cleaning and cutting pictures, the scan frame and pages made into a PDF, reading cards, licenses, passports, checks, registrations, insurance and membership cards, the PIN and the Social Security number, sharing with a person (keys, cards, the 6 words, People, shares and their pages), search and pills, copying, the Trash and Delete for Good, iCloud and how devices combine their changes, conflicts, daily backups, export and import, locking, the face check, and the vault of the first test build.

- Every test name starts with a number, such as `T-65`. `bash test.sh T-65` runs only the tests with that number and fails when there are none.
- The program runs in a scratch home folder of its own. Settings are kept in memory. No test reaches the real home folder, Keychain, iCloud, clipboard or network, and two tests (`T-16`) check exactly that, down to the bytes of the test program.
- Some tests end the program in the middle of a save on purpose and start it again, to prove that a crash leaves the last saved vault readable.
- A test that hangs is named and fails after 5 minutes, and a whole run after 35, instead of waiting for good.
- **`T-24` needs a Mac with a Secure Enclave and an unlocked screen.** It makes a key in the security chip and checks that it needs a person. On a Mac without one, the first `T-24` test fails with "this Mac has no Secure Enclave, so this cannot be checked here". So does a virtual Mac whose Secure Enclave makes keys but which has no enrolled faces or fingers: macOS refuses the key there with LocalAuthentication code -1000 before anybody could be asked. On a real Mac that answer, like any other, fails the test. While the screen is locked, macOS refuses the key and the test says so. Neither is a pass: nothing was checked.
- Reading pictures uses the Mac's own text recognizer. On a very busy Mac the first reading can take a while.

### The rules: `bash check.sh`

Checks what nobody should have to remember. `bash check.sh <word>...` runs only some of them. It ends with 0 when everything holds, 1 when a rule is broken, and 3 when a check could not finish because a part of the app is missing. Waiting is not passing.

| Word | Checks |
| --- | --- |
| `layers` | No file in `Core/` imports a screen framework, no screen reaches the vault, Keychain, iCloud or Face ID except through `AppModel`, no screen opens a panel for choosing or saving a file on its own, and no Mac screen opens a window of its own |
| `names` | No file names another app's iCloud container, Keychain names or file headers |
| `packages` | No third-party package but Sparkle 2.11.0, pinned by its checksum in `Design/updates.sh`, used only in `Mac/Updates.swift` inside `#if UPDATER` and built in only by the signed build of `Mac/archive.sh`. Only frameworks that come with the system otherwise |
| `network` | No way to the network in the app's code, and no exception for it in its settings. The one exception is the update check of a released Mac app: only this project's signed list of updates on GitHub, with Sparkle's system profile off and only signed updates allowed |
| `logs` | No log call that could carry a value from an item |
| `red` | No red in the app, and every color of the theme measured |
| `dashes` | No em dash in any file |
| `private` | No home folder path or co-author line in any file. In any commit message, whoever wrote it: no home folder path, no line that names what generated the change, and no co-author line that names a tool or a bot. A co-author line may name a person, as GitHub adds to a squash merge or when a reviewer's suggestion is applied. With the maintainer's own word list in `.git/info/private-words`, none of its words in any file, file name or commit message of the maintainer either; without that list this part is skipped and the output says so. A line of that list that is not a valid pattern fails the check |
| `library` | No way into the photo library but Save Image in the system's share sheet, which may only add to it, and no picture taken in as a file |
| `reasons` | Apple's privacy manifest explains every listed system call that the app uses, and nothing more |
| `version` | One version, set in the project, and one build number from `number.sh` for the iPhone, iPad and Mac apps |
| `number` | Build numbers: the day and a serial from 01, shared by the apps of one commit, always rising, at most 99 a day |
| `devices` | iPhone upright, iPad every way round and beside other apps, never the iPhone app on a Mac |
| `icon` | The usual, dark and tinted app icons, 1024 by 1024 without transparency |
| `mac` | Builds the Mac app for Apple silicon and Intel as it is released, unsigned, and checks it |
| `ios` | Builds the iPhone and iPad app as it is released, unsigned, for iOS 18 |
| `demo` | The release build of the iPhone app holds no demo code and no invented cards |

### The Mac app: `bash Mac/test.sh`

Builds the Mac app with its tests and runs its window off the screen with invented cards: the keys and pills, dropping pictures, the menus, locking when the Mac sleeps, its screen locks or the window goes, the marks on a copy, the update settings and menu line with a stand-in updater, sharing a card, a share, a picture and a file with stand-ins for the system's share menu and the save panel, and that every screen opens. No vault, Keychain, iCloud or clipboard of this Mac is touched. `bash Mac/test.sh T-162` runs only one number. `bash Mac/test.sh pictures <folder>` draws every screen, light and dark, into a folder.

### The iPhone and iPad app: `bash iOS/sim.sh`

Runs the app with invented cards in the simulators called **iPhone Air** and **iPad Air 13-inch (M4)**, without their window. The simulator has no Secure Enclave, camera or real iCloud, so a debug build for the simulator uses stand-ins for them. Release builds have none of them, and `check.sh demo` proves it.

- `bash iOS/sim.sh test` taps through the iPhone app with real touches, from `iOS/UITests`: adding, scanning with a drawn camera, reading and confirming, search with pills, copying, sharing, the Trash, conflicts, iCloud screens, export, the cover, the largest text, VoiceOver labels and the size of every target. `bash iOS/sim.sh test pad` does the iPad. Add test names, such as `bash iOS/sim.sh test testSearchPills`, to run only those. Pictures of each step go to `.build/taps`.
- `bash iOS/sim.sh shot <scenario> <screen> [dark] [big] [pad]` takes one picture into `.build/shots`. The scenarios and screens are listed at the top of `Core/DemoServices.swift`.
- `bash iOS/sim.sh traces` looks at the first bytes of every file the app has written in the simulator and fails if one is a picture.
- `bash iOS/sim.sh stop` stops the simulators that `sim.sh` started, and no others.

A picture proves nothing until somebody has looked at it.

### The Recovery Key at random: `bash test.sh T-715`

Plays random histories of several devices that change the Recovery Key, start over, turn iCloud off, are lost, and end in the middle of a step, with an iCloud that brings files late and in any order. In the end every device must be on one key that was never replaced, with every item and picture. The usual run plays a few chosen ones; `SEEDS=1-500 bash test.sh T-715` plays more of them, about a second each. What it cannot see is at the top of `Tests/KeySimulation.swift`.

### Several devices at random: `bash random.sh`

Plays random histories of several devices that add, change, delete and put back items and pictures, go offline, crash in the middle of a save, receive files late and in any order, and restore older vaults. After each run it checks that every device ends with the same items and that no picture was lost that nobody deleted for good while its 30 days were not over.

- `bash random.sh 100000` plays that many runs on all cores and prints each failing seed. `bash random.sh --seed 4711` replays one, step by step, made as short as it still fails.
- `bash random.sh --wrong` puts each wrong rule from `Tests/wrong-rules.txt` into a copy of `Core/` and fails if the random runs do not catch it. That shows the runs can find real mistakes.

## What GitHub runs

Every pull request and every change to `main` runs [`.github/workflows/test.yml`](.github/workflows/test.yml) on a GitHub-hosted Mac, with no secrets and no signing:

- **Build and test:** `test.sh`, every word of `check.sh` except `ios` and `demo`, and `Mac/test.sh`. A hosted Mac is a virtual Mac with no enrolled faces or fingers, so the one `T-24` test that makes a key that needs a person cannot be checked there. The workflow lets exactly that test fail with exactly that message, and fails on anything else. Run `bash test.sh T-24` on a Mac with Touch ID to check it.
- **iPhone and iPad app:** `check.sh ios demo`, and `iOS/sim.sh build`, which builds the app and its tap tests for the simulator without running them. It is a job of its own, so trouble with the iOS platform on the runner never holds up a change to the logic.

## What only real devices can show

No simulator or virtual Mac has these. Check them on a signed build before a release, with invented cards only.

**Locking**

1. Open the app on an iPhone. Face ID is asked before anything is visible. Cancel: nothing opens, and **Unlock** is there. Open the app switcher: it shows the cover, not a card.
2. Leave the app and come back: it asks again. Leave it in front for three minutes without a touch: it locks.
3. Start a screen recording, then AirPlay mirroring, with a card open. The app covers itself and says why. Stop: it is back where it was.
4. Add another face, or another finger on an iPad or Mac. TouchSafe asks for the Recovery Key and does not open with a wrong one. The Access PIN opens it as well. With iCloud off it waits one hour. Remove the extra face afterward.
5. On a Mac with Touch ID, open the vault and put the Mac to sleep, lock the screen and start the screen saver, each once. Each time the vault is closed, and opening it asks for Touch ID. Bring another app to the front: TouchSafe only covers itself.

**Adding**

6. Print an invented card, front and back, and scan it. TouchSafe asks for each side by name, takes the pictures by itself, cuts them at the edge of the card and fills in the fields. A hand that is not steady still gets both sides sharp without touching a small target. It takes less than a minute.
7. Print an invented passport page with very small print. At full zoom the small print can be read.
8. After scanning, viewing, sharing and locking, download the app's container in Xcode's **Devices and Simulators** window and search it for JPEG, HEIC and PNG data. There is none.

**Copying and sharing**

9. Copy a number, and the Recovery Key from Settings, on the iPhone and paste it on a nearby Mac within 20 seconds, then the other way round. After 30 seconds nothing is left to paste on the device that copied. **Show Recovery Key**, its **Copy** and **Export** each ask Face ID or Touch ID first, every time; cancel once and nothing is shown, copied or exported. On an iPhone with the Dynamic Island, after **Show Recovery Key**, after **Change Recovery Key** and its **Copy**, and after touching the PIN of a card or the number of an invented Social Security card: the key or the number is in view as soon as Face ID's sheet is gone, the copied key pastes on a nearby Mac, and the words say "Copied". The logic tests (`T-500` to `T-507`) play the sheet in each order a device may use, the app back up to seconds after the answer; only a real device shows the order it uses.
10. Share a picture to Messages and to Mail. In the share sheet choose **Copy** and paste on the Mac, then try again after 30 seconds. Choose **Save Image**: iOS asks once whether TouchSafe may add to your photos, the picture is in Photos, and TouchSafe goes on. Try it with a no as well, and with a shared album.
11. Look for TouchSafe in Apple's Passwords app on the iPhone and the Mac. The Recovery Key is not readable there. Its Keychain item is called TouchSafe recovery key.

**Several devices**

12. Turn on iCloud on the iPhone, then connect the Mac. Add a card with pictures on the iPhone and open TouchSafe on the Mac: the card and its pictures are there. Delete it on one device and put it back on the other.
13. Change the same card on two devices while one of them is offline. Both versions are kept, and choosing on one device ends the question on the other.
14. On the Mac, take a picture with a nearby iPhone from the File menu.

**Speed**

15. With 200 cards that have large pictures, the list is on the screen within a second after Face ID and scrolls smoothly. A picture fills the screen within half a second of a touch.

**The Access PIN**

The logic tests (`T-182` to `T-189`) use a chip in memory in place of the Secure Enclave, so these only a real device can show:

16. Set an invented Access PIN in Settings on the iPhone, the iPad and the Mac. Face ID or Touch ID is asked once more, and no system sheet or dialog asks for the PIN. Cancel Face ID on the door, choose **Use Access PIN** and open with it.
17. Type a wrong PIN 5 times: TouchSafe waits 1 minute and the field is gone until then. Restart the device during a wait: the wait begins again. Delete and reinstall the app: the wrong tries are still counted.
18. Cover the camera or use a finger that is not set up until Face ID or Touch ID locks itself. The Access PIN still opens.
19. On a Mac with its lid closed and no Touch ID keyboard, the Access PIN opens.
20. Add another face (step 4): the door asks for the Recovery Key and offers **Use Access PIN** beside it. The right PIN opens, and the new face opens by itself from then on. Remove the extra face afterward.
21. Turn the PIN off in Settings: Face ID or Touch ID is asked first, and **Cancel** leaves it on. Then remove the device passcode and set it again: a PIN set before that no longer opens anything.

**The PIN and the Social Security number**

22. Open an invented card with a PIN while TouchSafe is open. Touching the PIN asks Face ID or Touch ID every time, shows it for ten seconds with the ring, then covers it. It cannot be copied. The picture of an invented Social Security card stays blurred until Face ID or Touch ID, and **Copy** of its number asks first, and then arrives on a nearby Mac like a copied number, gone after 30 seconds.

**Scanning pages and files**

23. Print an invented page on US letter and one on A4. **Scan Pages** frames each upright, **Turn Frame** turns the frame for a page that lies, and three pages with **Add Page** and **Done** become one PDF file of the item. It opens in Apple's viewer with three pages in the right order and the right way up.
24. Open a file of an item in Apple's viewer, then share it to Mail. After closing each, and after a lock, download the app's container in Xcode and look in its temporary folder: no copy is left.

**Sharing with a person**

25. On two iPhones (or an iPhone and an iPad) of two different people, each with a name set: on one, Settings, People, Add Person, Show My Code; on the other, Scan Their Code. Both are in People. Then share an invented card with a picture, a file and a PIN by AirDrop. The other device opens it from Files, Downloads with one touch, shows the sender, the kind, the title and the picture count, and Add Item adds it with its picture and file and without the PIN. Open the same file again: it is refused as Already added. Open a new share more than 24 hours and 2 minutes after it was made: it says when it expired, with the date when that was on an earlier day.
26. Apart: Send My Card by Messages to a person on a call; they open it (on an iPhone or iPad after **Save to Files**, see step 40), see the 6 words and touch Send Your Card Back. Both screens then show the same 6 words; both touch They Match. Share an invented Social Security card: its number, its picture and its file stay behind unless ticked, and with one ticked, choosing the person asks Face ID or Touch ID first.

**Updates of the Mac app**

Only a released copy has the updater, so these need two signed and notarized releases of the Mac app, each with its `appcast.xml` attached, the older one installed in Applications. `Mac/test.sh` (`T-470` to `T-473`) checks the settings, the rule between the two switches, the menu line and the badge with a stand-in updater, and `Mac/archive.sh` checks that every program in a signed copy is signed as Apple requires and that the appcast and the disk image match the key in the app. What only a real update shows:

27. Open the older version. Within a minute the TouchSafe icon in the Dock has a badge, and the TouchSafe menu says **Update to** and the new version. No window opens, and nothing takes the focus.
28. Open an item and start editing it, then choose that line. The update window comes only after the form is closed. Its link opens the release page.
29. Copy a number and choose **Install and Relaunch** right away: TouchSafe closes only after the copied number was cleared. It opens again locked, the TouchSafe menu shows the new version in **About TouchSafe**, and the items are there after one Touch ID prompt. iCloud says it is on, and the Access PIN still opens.
30. Choose **Check for Updates…**. It says that you have the newest version.
31. Turn off **Check for updates automatically**. **Install updates automatically** goes off with it and cannot be turned on. Quit and open TouchSafe: it does not look. **Check for Updates…** still does.
32. With both switches on and an older version installed, leave the Mac alone. After two minutes the new version is running, locked.

**Settings and Face ID or Touch ID**

Use invented items only. The logic tests (`T-637` to `T-640`, and `T-641` on the Mac) count every question a stand-in for Face ID and Touch ID is asked; a real device shows the system's own dialog:

33. Open **Settings**, on the iPhone, the iPad and the Mac. Nothing is asked. Visit Devices, Daily Backups, People, Access PIN, Export, Import and the iCloud group: no page asks.
34. In Settings, do each of these and check that each asks for Face ID or Touch ID once, every time, with its own words: Show Recovery Key, Copy Recovery Key, Change Recovery Key, Change Access PIN, Turn Off Access PIN, Export, Remove (a device), Start Over in iCloud, Delete the iCloud Copy (also Delete the Rest) and Turn Off iCloud (Keep the iCloud Copy). Setting a first Access PIN asks too. Delete the iCloud Copy asks at the moment you delete, never when its page opens. Cancel the prompt: nothing changes and Settings stays open.
35. With Settings open and a File Password typed, put the Mac to sleep, then wake it. Repeat with Lock Screen and the screen saver, and on the iPhone and iPad with the side button and with leaving the app. Settings must be gone after the unlock, and anything typed or shown (a Recovery Key, a PIN, a File Password) must be gone with it.
36. On the Mac, open a Settings page and type something in it, click another app, then come back. The page is closed and what you typed or showed is gone, and the Settings list is still there. Leave TouchSafe alone for 180 seconds: it locks, and Settings is closed.
37. Cancel Face ID or Touch ID on the door and use the Access PIN. Everything in Settings opens, and the ten actions in step 34 still ask for Face ID or Touch ID; the PIN is never offered for them.
38. Turn on Airplane Mode, then open a share or card in iCloud Drive that is not downloaded to this device. "Opening the file securely…" goes after 12 seconds, and TouchSafe says "This file could not be opened".

**Cards and shares in 1.6.3**

Use invented items only. Both devices need 1.6.3 or newer: an older version refuses a share that opens for 24 hours, and says it was changed. The logic tests (`T-642` to `T-645`, and `T-646` to `T-649` on the Mac) use stand-ins for the save panel and the system's share menu.

39. Share an item, leave the file alone for more than 10 minutes, then open it on the other person's device within 24 hours. It opens on Shared With You.
40. Send a card from a Mac to an iPhone by Messages. In Messages, touch and hold the file, tap **More**, choose **Save to Files**, then tap the file in the Files app. TouchSafe opens the card. Do the same with a share, and both again on an iPad.
41. On the Mac, choose **Save as File…** in the share menu in all three places: **Send My Card**, **Send Your Card Back**, and **Share via TouchSafe** on an item's page. Each time, pick a folder and choose **Save**. The file is there, stays there, and opens in TouchSafe on the other person's device. After a saved share TouchSafe says "Saved a file for" and the name, never "Shared with". After **Send Your Card Back**, on the iPhone, the iPad and the Mac, the page says that the card is on its way only once it was sent, never before, after a Cancel or after a save. On an iPhone and an iPad, choose **Save to Files** in the share sheet for the same three: TouchSafe says that the file is saved, never "Shared with" or "on its way".
42. Save a card again to the same folder under the same name. The Mac asks whether to replace it. Replace it once, and check that the new file opens.
43. With the save panel open, click another app and wait a few seconds, then come back. The panel and the page under it are still there, and **Save** still writes the file.
44. With the save panel open, lock the screen (Control-Command-Q), then unlock. The panel is gone and nothing was saved. Repeat with putting the Mac to sleep, and with leaving the panel open for more than 5 minutes.
45. On an iPhone, an iPad and a Mac, open **Send My Card** and send nothing for more than 5 minutes. On the iPhone and iPad the share sheet closes; on the Mac the share menu closes and **Choose How to Send** goes. The page stays, and **Send Again** offers a new file, which opens on the other device.
46. On the Mac, the system's share menu opens by itself in all three places: **Send My Card**, **Send Your Card Back** and **Share via TouchSafe**. It opens inside the TouchSafe window, above its bottom buttons, also after going to another page and back. Close it with Escape: the page stays, and **Choose How to Send** opens it again. Choose **AirDrop**, **Messages** and **Mail** once each for a card and a share. Each opens over the TouchSafe window with the one file, and the page says that it was sent only once it was.
46a. On the Mac, share an invented picture. The menu has the system's ways, one **Copy** and **Save as a File…**. Choose **Add to Photos**, **Notes**, **Mail** and **AirDrop** once each: the picture arrives. Before you choose, the menu shows TouchSafe's sign and **Picture from TouchSafe**, never the picture. What arrives has its own name, such as "Card front". Then share a file of an item, and wait with an open mail window for a minute: the attachment is still there when you send it.
46b. With the menu open, lock the screen (Control-Command-Q) and unlock: the menu is gone, and nothing was sent. Open it again and leave it alone for more than 5 minutes: it closes by itself, and three minutes later TouchSafe is locked.
46c. On the Mac, begin **Take Photo** with a nearby iPhone, lock the Mac before you take the picture, unlock, open the File menu, and take it: nothing comes in, and TouchSafe says that the picture was not added. Then begin **Take Photo** in the form of one item, click another app before you take it, and come back: the picture is in that form. If macOS lets you close the form and open another item while it waits, the picture goes into neither, and TouchSafe says so. **Scan Documents** with two pages adds both, as pictures or as one PDF. Write down which macOS it was.
46d. In the menu for a picture, and then in the menu for a file of an item, look for a **Copy** that is not ours: a file must have none, and a picture exactly one. If there is a second one, or one for a file, choose it, wait 30 seconds and paste in another app: what still pastes stays on the clipboard for good, and the system's Copy does not go through TouchSafe. Write down which macOS it was.

**The window of the Mac app**

47. On a Mac with more than one display, resize the TouchSafe window, move it to another display and close it. Put the mouse on each display in turn and click the icon in the Dock, or open a card or a share in Finder there: the window opens on the display with the mouse, in the middle from left to right, its top edge right under the menu bar, whole and in the size you gave it. Zoom it, close it and open it: it has the size you last dragged it to, not the zoomed one. With the window closed and TouchSafe in front, choose **Window → TouchSafe** with the mouse, then with Command-1: the click opens it on the display with the mouse, the key on the one you are typing on. The same is true after quitting, after hiding the app, and with the mouse at the very top of a display that has another one above it. While the window is open, move it, put the mouse on another display and click the icon in the Dock: it stays where it is. Unplug another display: it stays. Unplug its own, or choose a larger Dock or a lower resolution that hides a part of it: it moves just far enough to be whole again. Make it larger than your smallest display and unplug the large one: it becomes smaller, and when the large one is back it has its size and place again, unless you moved or resized it meanwhile. Do the same with the window in full screen while you unplug. Lay it across two displays and connect or unplug a third: it stays. **About TouchSafe** opens under the menu bar of the window's display. A window that you minimized or put in full screen comes back as macOS does it.

**Start Over in iCloud**

Use invented items and an Apple Account whose TouchSafe files in iCloud you do not need. The logic tests (`T-653` to `T-655`, `T-658`, `T-659` and `T-700` to `T-715`) play every failure with a folder in place of iCloud.

48. On a device that is not connected and does not have the Recovery Key, choose **Start Over in iCloud**, confirm, and lock the device right away. Open TouchSafe again. Either **Settings → Recovery Key** says **Not saved yet** and shows the new key after Face ID or Touch ID, or iCloud is still off, no folder named `Set Aside` from this time is left, and the devices with the old key go on syncing. A folder named `Not Put Back` holds what could not go back to its place; it stops no device, and nothing is erased. Choose **Start Over in iCloud** again: it finishes, and the other devices then ask for the new key.
49. With three devices, change the Recovery Key on one, then turn iCloud off on it, choose **Start Over in iCloud** where it is offered, or sign a fourth device in to the same Apple Account while the first one starts over. The new device never connects with the first key by itself, and typed, that key is refused as replaced by a newer one.
50. Start over on one of two real devices while the other one is offline. Bring it back online and write down the order in which the changes arrive: the files leaving the top, the folder `Set Aside`, the notes, the new file. The device stops and asks for the new key in every order.
51. On a Mac and on an iPhone that have just signed in to iCloud, write down three times: when iCloud's list is complete, when it names the first file, and when that file is in the folder. An empty list must not be complete for more than ten seconds before the first file is named.

If a check fails, keep the error text, the device, its system version and the version of TouchSafe from Settings. Never share a screenshot that shows a real card or document.
