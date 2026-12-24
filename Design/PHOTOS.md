# How TouchSafe stores photos

Status: built on 2026-12-18.

## In short

- Every photo is its own encrypted file, with its own random key. It is written once and never changed.
- The vault holds the text and, for each photo, only its ID, key and size.
- Changing a text field rewrites the small vault file. No photo is written or uploaded again.
- Every device keeps its own copy of every photo, so a passport opens without a connection.
- Daily backups name photos and do not contain them.
- When two devices changed the same item without knowing of each other, everything is kept, and the app warns and lets the person choose.
- Nothing is erased because it looks unused. A photo goes only after a person deleted it.

## Where things are

| Place | What | Encrypted with |
|---|---|---|
| `vault.v1` on the device | Items, photo entries, Trash and change marks, in one file | A key in this device's Secure Enclave, opened by Face ID or Touch ID |
| `vault.previous` beside it | The vault before the last combined change | The same |
| `Photos/<photo ID>` on the device | One photo | That photo's own key, which is in the vault |
| `TouchSafe-<device>` in iCloud | What this device knows: items, photo entries, Trash, marks, the IDs of the photos its daily backups need, and of those whose picture it does not have, the name of each device, the devices that were removed, and the day it was last used | The Recovery Key, shared through iCloud Keychain |
| `Photos/<photo ID>` in iCloud | The same encrypted bytes as on the device | That photo's own key |
| `History/<device>-<day>` in iCloud | One small copy for each day with changes, the newest 30, without the Trash | The Recovery Key |

The container is TouchSafe's own, `iCloud.com.rapidcrush.touchsafe`. It is not shown as a folder in iCloud Drive, so a photo is not deleted there by accident. Somebody can still delete all of the app's data in the iCloud settings. That counts as "Deleting the iCloud copy" below: every device keeps everything it has, and turns iCloud off.

Apple can see how many files there are, how large they are and when they changed. It cannot see what is in them or which item a photo belongs to.

## A photo

1. The picture arrives in memory from the camera, the document scanner, the photo picker, a file or the clipboard.
2. It is straightened, cropped and drawn again as a new JPEG with a longest side of about 3000 pixels. Where the edge of a card is certain, the table around it is cut away. A shadow is evened out only when the table beside the card is darker there, too, so a printed design stays. Without that certainty the picture stays as it is, and until it is saved one touch brings back the picture as it was taken. The round corners of a card are not in the file: they are drawn when it is shown. Drawing it again leaves out location, camera details and dates. The exact size is settled by measuring real pictures of small print.
3. It gets a random ID and a random 256-bit key and is sealed with AES-256-GCM. The header `TouchSafe/photo/1` and the ID are authenticated with it. So a damaged photo, or one put in the place of another, does not open.
4. The entry in the vault holds the ID, the key, the size of the sealed file, width and height, the side (front, back, other) and its change marks.

A key is used for one photo, once. Cropping a saved photo again makes a new photo, and the old one goes to the Trash. The limit is 10 MB for one sealed photo.

**No unencrypted photo is written by the app**: no thumbnail, cache or temporary file. Opening a photo decrypts it in memory, and locking drops it.

**While the app is unlocked, the pictures are in view.** An item with a front picture shows it, sharp, in the list, on its page and in its form. The small versions are made after unlocking, only for what is on the screen and shortly before, at most 48 MB of them. They live in memory only and go at every lock together with the keys. An item without a front picture shows a drawing. The price is plain: whoever stands beside an unlocked app can read what is printed on the pictures, also the number of a card. The number and the codes as text stay covered until Show. A form that is being filled in stays in memory when the app locks, and is gone if the app ends. The app covers itself whenever it leaves the front, before iOS takes its picture for the app switcher. The photo picker is asked for data, never for a file.

## Saving

An entry never names a photo that does not exist on this device.

1. Seal the photo, write it to the device under a waiting name, read it back and open it.
2. Write the vault with the new entry, in one step, as TouchOTP does.
3. Give the photo file its final name.
4. Write the sealed photo to iCloud as a new file, in one step, and read it back.
5. Write this device's file in iCloud.

| The app ends | What the next unlock does |
|---|---|
| before 2 | The item is as it was. The waiting file is erased, because the vault does not name it |
| between 2 and 3 | The vault names the waiting file, so it gets its final name |
| between 3 and 5 | Sends what is missing |

One lock covers steps 1 to 3 and the cleanup of waiting files, so a second window cannot erase a photo that is just being saved. Nothing that was saved before is touched at any of these points. A file with a final name is never erased for being unnamed.

The Trash is inside the vault file. TouchOTP needed a second file because an older version would have dropped it. TouchSafe has no older version, so one file changes in one step.

Build 1.0.19 saved a simpler vault, without a Trash for items and without what several devices need. The first unlock brings it up to this format in one step, and the old file stays beside it as `vault.previous`. Photos are not touched. Pictures that were removed with that build get their 30 days from that moment.

## Receiving

- iCloud delivers files in any order. An entry can arrive before its photo.
- Every device asks for every photo it does not have, without the item being opened.
- A photo that arrived is kept only if it opens with its key.

| The app shows | When |
|---|---|
| the photo | it is on this device |
| Downloading | iCloud lists it and it is on its way |
| Not on this device yet | iCloud does not list it here. The other device may still have to send it |
| Offline | iCloud cannot be reached |

None of these says missing or deleted.

**Sending again.** A device sends a photo again when it has the photo, the photo is live or in the Trash, and iCloud's list is complete and does not have it. It does so only after it has read and combined the file of every device in this visit, so that it does not bring back something another device has just erased. A photo that was never sent is noted as such in the vault and needs no such check.

**A damaged file.** A photo that was downloaded completely and does not open is noted in this device's own file. A device that has a good copy writes it again if the file in iCloud differs from its own. The device that found it does not erase anything. Before that it looks in the other places where iCloud can have the photo: beside it under the name that iCloud gives to a second file, such as `Photos/<ID> 2`, and in the folders of a Start Over. A good one from there is kept here and put in the place of the damaged one.

A device sends a photo only after its key opened it, so a damaged one never goes to iCloud and never over a good one there. A damaged one that is found here is noted in this device's file too, and gives way to a good one as soon as iCloud has it. Versions before 1.6.4 send what they have without looking.

## How changes combine

Every text, every photo and every item's place (in the list or in the Trash) is a value of its own. A change to it has a mark, which is a counter and the device, and remembers which changes its device had seen at that time. Clocks are not used.

- An edit replaces the version that the person was looking at. A choice replaces everything that was offered.
- An item is deleted only if every change that is in it now was seen by a deletion. Several deletions count together. So two devices that each changed an item and then deleted it do not bring it back.
- Two changes that had not seen each other were made apart. Then **both stay**, however many there are, until somebody chooses.
- When one device kept or changed something and another removed it without knowing, it stays.
- Combining files never counts as a change. The same files lead to the same result on every device, in any order.

From this follows:

| Made apart | Result |
|---|---|
| Photos added on two devices | Both photos stay, with a warning |
| Text changed in different ways | All versions are kept until the person picks one, with a warning. The list shows the one with the highest mark |
| Text changed on one device, a photo added or removed on another | Both count. No warning |
| The same text entered on both | One version. No warning |
| Item deleted on one device and changed on another | The item stays in the list, with a warning |
| Photo replaced or removed on one device, and kept or given another side on another | The photo stays, with a warning |

### The warning

- The item has a sign in the list and a line at the top: "Changed on two devices. Choose what to keep."
- The person sees the photos and the versions of the text next to each other, each with the device it came from. Of the texts the person picks exactly one. Of the photos the person keeps those of one side, of the other, or all.
- Each text that was not picked waits in the Trash for 30 days as an item of its own, without photos. It can be read there and put back. A choice never makes a second item in the list.
- When two devices pick different texts without knowing of each other, nothing is lost: the question returns with both texts.
- A choice is an ordinary change. It writes a new mark on everything it decided about, also on what was kept. What was not kept goes to the Trash for 30 days.
- One thing about the warning is saved: which photos a choice decided about together. Otherwise photos that were all kept would raise the question again. Everything else is worked out from the marks. The warning is there as long as there are changes that were made apart and that no later choice has seen. So a choice on one device ends it on all of them, and a choice that did not know of another choice brings it back with everything still there.
- Until somebody chooses, the item works as usual. The warning never blocks opening, copying or editing. Editing the phone number while the warning is open replaces the version that was shown. The other version stays, and so does the question.

Marks exist from the first save, also while iCloud is off. So turning iCloud on is an ordinary combination.

**Guards**

- A device never writes over its own iCloud file while that file knows more than the vault does. Nor over one that came since the visit read it, nor while iCloud names a newer one than the one that is here, as after a restore, or has not brought it: nobody may have read that one. No time ends this, because iCloud can be stuck for many hours. Until then every change stays on the device, and Settings says that this device's own file is still on its way. The device goes on by itself once the file is iCloud's newest, also when that is the same file again. The same goes for the file of an earlier ID before it is removed, and for a daily backup before it is written over, moved, sealed again or removed by its age, and for the place that it moves to. One that cannot move stays under the earlier ID, where this device goes on reading and cleaning it.
- **The way out is a person's.** While an older file is here, Settings adds after two minutes of looking that turning iCloud off here and on again helps. Not while the file is not here at all: then a Recovery Key that is typed can be refused, because no file proves it. When iCloud is turned on while the device's own file has not come, or is not the newest, the device takes a new ID and sends its file under that one. The old file stays, as the file of an earlier ID, until it was read. The two minutes are only for those words. The app never takes a new ID for this by itself: iCloud can say for a moment that a file is not the newest, and each new ID stays in the files of all devices.
- A device remembers its own highest counter in its own Keychain, not in iCloud. When the vault is behind it, or behind the device's own iCloud file, an older vault was restored. The device then takes a new ID before its next change. Otherwise others would take the change for an old one. It remembers its earlier IDs, and once their files are combined it removes those files and takes over their daily backups. The same goes for a new vault after one was set aside, as soon as the Recovery Key opens the old file.
- Files from a newer format are left alone, and the app asks for an update instead of guessing. What an older version keeps and what makes it stop is in `Design/FORMAT.md`.
- The vault remembers the Apple Account whose iCloud the person chose. With another one the app reads nothing there, sends nothing, shares no Recovery Key and erases no photo file, here or there, until the person has decided. The vault opens and saves as always, and its Trash counts its days. If the person chooses the new iCloud, every photo that is on this device is sent there. What is in the old one stays as it is. The app says which photos are only there.
- Whether an older vault was restored is checked before anything else is written, also before the question about the Apple Account.
- A vault that cannot be opened is set aside together with its `Photos` folder. Neither is erased.

## The first start and the Recovery Key

The app offers iCloud once, after it was opened for the first time. Later it is in Settings. While it looks, the list can be used as always.

- With files in iCloud and the Recovery Key in iCloud Keychain, one touch connects. Without it, the key is typed or pasted from another device. A key that does not fit changes nothing.
- An empty list is believed only after iCloud said that it is complete and ten seconds have passed, a minute after a Start Over. Then the app offers to turn iCloud on. It does not ask about other devices. It looks once more at that touch, connects if something has turned up, and only otherwise makes a new Recovery Key.
- So a device whose iCloud is late can make a second Recovery Key. Each file shows when its key was made. The older key stays: the device with the newer one offers to connect, takes the older one and writes its file and daily backups again with it. Both then have everything. Until then each side keeps its own, and nothing that needs the answer of every device is erased. Each Recovery Key has an entry of its own in iCloud Keychain, so none replaces another.
- A new Recovery Key is shown at once. Settings says "Not saved yet" until the person says that it is kept somewhere else. Whoever typed it has it.
- Turning iCloud off ends reading and sending on this device. The items, the photos and what is in iCloud stay. Its file is written once more with `off: true`, its last word, so that another device may delete the iCloud copy. Without that word, for example offline, it still counts there.
- The vault keeps the earlier Recovery Keys of its own daily backups, so that they can be opened after it takes another one. They never leave the device.

**Other faces or fingers.** When the faces or fingers that this device knows have changed, Face ID or Touch ID alone does not open the vault. The Recovery Key is asked for once, or the Access PIN when one is set, since that opens the vault by itself after Face ID said no. Either one trusts the new faces from then on. Without iCloud there is no Recovery Key, and then the vault opens after one hour, also with the Access PIN. An hour that was interrupted by a restart begins again. An hour that has begun holds for the PIN also while Face ID is locked and the faces cannot be read. When what the device remembers about the faces cannot be read, neither Face ID nor the PIN opens the vault until it can.

## Which Recovery Key connects a device

iCloud Keychain keeps every Recovery Key that was made, so what iCloud Drive holds decides. The rules are in one place, `CloudBox.choose` and `CloudBox.replaced`, for iPhone, iPad and Mac.

- **Replaced.** A key is replaced when it locks a device file in a `Set Aside …` folder, or when its note, in `Keys` at the top or in a `Set Aside …` or `Not Put Back …` folder, names a later key that is known to exist: one that locks a device file that is here or is in iCloud Keychain. A device file that iCloud names and has not brought could be the one that shows it, so it is waited for, up to two minutes. After that the key connects when it is typed, and when the file comes later, the note leads on. The newest key, typed, connects then too, when iCloud Keychain has it: its only file can be the one that never comes. A file with a key that was changed, and that iCloud Keychain does not have, is no reason against it. A note alone does not count, because the device that wrote it may be lost, and with it the only copy of the new key. This is **certain**. It is **inferred** when the key that the note names is nowhere itself and was changed again, and a device file at the top has a key that none of the notes names: that is probably the newest one, and can be a stranger's. A note that iCloud names and does not bring counts as inferred too, once the time for it is up.
- **A replaced key, certain or inferred, never connects a device:** not from iCloud Keychain, not typed, and not because an old file at the top still opens with it. It is never offered to another device. Typed on a device that is not connected, it can still give the items that it opens, see "Get My Items". That is the only difference a typed key makes, so nobody is refused the only key that still opens their items. Any other typed key is tried on every device file at the top except the device's own. Files at the top that only replaced keys open count as files without a key: the page asks for the newest key and offers Start Over, which finishes one that was begun.
- **From iCloud Keychain** a key is taken when it opens a device file at the top. With no such file it is taken only when it is the only one, and iCloud shows no note and no folder of a Start Over. In every other case the page waits, then asks the person to type the key, says that TouchSafe in iCloud was started over or its key was changed, and offers a new copy only as the person's own choice, with Start Over. With no file to check it against, a typed key counts when iCloud Keychain has it and it was not replaced. Turn On is offered only when iCloud Keychain has no key that was not replaced.
- **Age never picks or refuses a key.** Each salt begins with a time, and the clocks of devices differ. Age only says which of two keys made apart stays.
- **Nothing is taken before iCloud's list is complete**, or while a device file that was set aside, or a note about a key that is there, has not arrived.
- **The waits.** Ten seconds before an empty list is believed. A minute when there is no device file at the top after a Start Over, or when nothing proves the key. Two minutes for a file or note that iCloud names and does not bring. A key of iCloud Keychain whose own note never came is left out then and never taken, and another one that a device file proves connects with one touch. Otherwise the page says that it is missing, and the person checks the connection or types the key, or starts over while a device file is at the top. No key is ever taken because the time is up. A first Turn On, and Connect with a file at the top, wait no longer than before.

A connected device follows the same rules. It is left behind when its own key was set aside, or when the notes lead from its key to one that was. When its own file is gone from iCloud, and every device file there has a key that it never had, it asks for that key: another copy was begun, or this device was removed and the key was changed. It looks again only when those files change. It never offers to take a key that was replaced from another device; it says instead that a device still uses such a key.

## Get My Items

A typed key that was replaced and that opens at least one device file at the top connects nothing. On a device that is not connected, and once iCloud's list is complete and the notes and device files are here or their time is up, the page says that a newer key replaced it, or may have, that another device shows it, how many devices' files it does not open and when the newest of them was changed, and offers **Get My Items** or Cancel. While a device file at the top is not here, nothing is offered: the page says how many iCloud has not brought. Once the time for them is up, the person may go on without them, and the question and the result name how many could not be read, because this key may open them too. When iCloud Keychain has a newer key that connects, the page offers Connect, with a quiet Type Another Recovery Key below it, and the question says that connecting comes first. The code is in `Core/OldItems.swift`.

- The files that the key opens are combined with each other in memory. Of their list, the items come in that this device has no record of: not in the list, not in the Trash, not deleted for good here. Nothing here is changed, deleted or erased, and no deletion or removed device of those files comes along. People and daily backups are not read.
- An item keeps its ID, so when this device connects with the newer key later, the same items meet. What was changed on one side since wins without a question, also a Delete for Good, and a question comes only when both sides changed the same item.
- When everything in those files comes, the items keep their marks too. When something stays behind that this device never saw, such as an item in the Trash there, they cannot: with the marks this device would say that it knows what it did not get, and a deletion or edit here would then take that along in silence. So each item comes as a copy with marks of this device. A copy names the changes that it repeats (`copies`), gives way to them and to whatever took their place, and knows of this one item what they knew, so an edit or deletion made over it counts as one made over them. That holds until this device was together with an iCloud of which every device file was here, or had all its time to come. Until then it does not write its own file, because others would take a copy for a change. Then what is still a copy is a change of this device like any other. No file in iCloud, no daily backup and no export ever speaks of copies.
- When a picture of an item did not come, deleting that item here before connecting asks later, because nobody here saw that picture. A picture in the Trash of an item that comes goes into the Trash here. It is waited for while iCloud names it, nobody is asked about it, and the result names it when it did not come.
- A device file that is damaged, or from a newer version, is counted in the question and in the result. One with damaged contents shows only when it has the key of a file that opens.
- An item that is here already, also in the Trash, keeps its words. Words of it that this device never saw go to the Trash for 30 days, because the device that wrote them may be lost. Pictures that only the old file has for such an item are not brought, and are named.
- Pictures and files are fetched from the top, also from a double beside the one in its place, and from the folders of a Start Over, each proven with its own key. A damaged one that lies here gives way to a good one, in the same step as the vault is written. One whose ID a picture with another key has here is made up and stays out. A damaged one in iCloud is nothing to wait for. When some do not come, nothing is written, they are named, and the person goes on without them or not at all. Then the vault is written in one step. A lock, or an end of the app, before that brings nothing.
- The key is in no vault and in no iCloud Keychain through this, and is forgotten when the step ends. iCloud is not written and no note is changed. Start Over stays the separate choice it is.

This is not the import of an exported file: that one always gives new marks, and brings back what is in the Trash here.

## Starting over

For somebody who lost the Recovery Key. A device that is not connected, and finds TouchSafe files in iCloud that it cannot open, offers "Start Over in iCloud" below the field for the key, as a quiet choice beside Not Now and Connect. A device that is connected turns iCloud off first.

1. A warning says what happens: what is in iCloud cannot be opened without the old Recovery Key, it is set aside and not erased, a device that still has the old key can still open its own items, and this device starts a new iCloud with a new Recovery Key. Start Over, or Cancel.
2. Face ID or Touch ID. Without it nothing changes.
3. Once iCloud's list is complete and every device file is here, or two minutes were not enough for one that iCloud names and does not bring, every TouchSafe file in iCloud is moved, byte for byte, into a folder of its own inside the container, such as `Set Aside 2026-12-19 15.30.12/`: the device files first, then `History`, `Keys` and `Photos`. A new Recovery Key is made in the same step. A device file that never came is moved too when the system can move it, and otherwise stays where it is, which stops nothing: the question before says that it is set aside unread. When it arrives later, its key was set aside with the other files, so it asks nobody and connects nobody, and a device that had that key brings what is missing from it, as from any late file.
4. This device connects with the new key. Its items and photos are kept and become the new iCloud, every photo it has is sent again, and the new key is shown at once with "Not saved yet".

**Everything or nothing.** The new Recovery Key is made before anything moves. Then it is kept in the vault, or everything goes back: never neither, or every device would wait for a key that nobody has. It goes back when one move fails, when the vault cannot keep the key, and when the vault locks in between; an iPhone or iPad is asked for time to finish. The device files, which moved first, go back last, each in one step that fails when its place is taken, so nothing is ever moved over a file that came there meanwhile, and nothing is erased. Then the empty folder goes. What cannot go back stays in the folder, which is renamed to `Not Put Back …`, a name that stops no device. When that fails too, the page says that Start Over stopped halfway. In both cases Start Over is offered again, and it finishes.

**Put back while another device had seen the folder.** That device stopped for the new key. It looks every few seconds whether its own key is still set aside, goes on with it by itself once it is not, and its page closes.

**The app ended in the middle.** Nothing is undone at the next start. The device that began it finishes it: with Start Over while files of devices are left at the top, and with Turn On when there are none, also when its iCloud Keychain has the old key and when its faces have changed. Until then the devices of the old key keep their items and write nothing. When that device is lost, nobody has a new key. So a device that was left behind never says that there is one: its page says to type the new key, or, when no other device has one, to turn iCloud off there and on again. Then it is a device that is not connected, and it finishes the Start Over itself.

**Device files in a `Not Put Back …` folder.** A device whose own file is in there, locked with its own key, while no device file is at the top, knows that the iCloud copy was not deleted, and writes its file again. Not when another device's file says that it was removed. When that cannot be known, because a device that its vault knows has no file there that opens, it writes nothing and says what to do. When the files at the top all have a key that it never had, somebody began another iCloud, and it asks for that key. Nothing in the folder is moved or changed.

**A picture that an item still names and that is not at the top** is read from a `Not Put Back …` or a `Set Aside …` folder: the device that sent it may be gone, and the one that started over may never have had it. Its own key proves it, and the device sends it to the top again, as any picture that is missing there. One that was deleted for good is named by no item and is never looked for. The daily backups in those folders are not used again.

**The folder that was set aside** is never read as anybody's iCloud again, except for a picture that an item still names, never written to, and never erased: not by the 30 days, not by Delete for Good on any device, not by removing a device. Only Delete the iCloud Copy erases it, with everything else. Erasing in iCloud only ever names `Photos/<ID>` at the top. Only the salt at the start of each device file and the key notes in there are read, to know which Recovery Keys were replaced. When a typed key opens nothing that counts, it is also tried on the device files there, to say that it was replaced.

**A device that still has the old Recovery Key** sees, at its next visit, that its key is in the folder that was set aside, or that the notes lead from its key to one that is: it can have been away while the key was changed, before the Start Over. It then reads, writes, sends and erases nothing in iCloud, so the two keys never mix. Its items, photos and Trash stay as they are and it keeps working. It opens the page "TouchSafe was started over" and asks for the new key, typed or from iCloud Keychain. Only files with a key that was not set aside count there, so the old key is refused. Once connected, its items come together with the new iCloud as with any connection. While its own file in that folder is still on its way, it cannot tell yet and waits, writing nothing. For another file or note there that it needs to tell, it waits two minutes.

**A late file.** A device that was in the middle of a visit at that moment can write its file once more at the top, with the old key. The device that started over never takes such a file for an older key to connect to. It says "A device still uses a Recovery Key that was replaced", and erases nothing that needs the answer of that device, as for any file it cannot read. That device stops at its next visit and writes its file with the new key once it is connected.

## Changing the Recovery Key

Settings, Recovery Key, offers a quiet "Change Recovery Key" on a connected device. A warning says that a new key is made, that the old one stops working at once, and that a device that was off for a long time will ask for the new key, so it is saved before the page is closed. Then Face ID or Touch ID. Without it nothing changes.

1. A new Recovery Key with a new salt is made. The vault takes it and keeps the old one beside it, and notes that the person changed it. The new key goes into iCloud Keychain under an entry of its own. It is shown at once, "Not saved yet" until the person says it is kept.
2. The next visit to iCloud writes a note sealed with the old key, `Keys/<salt of the old key>`, that holds only the salt of the new one. It tells a device with the old key that the new one replaces it, and is no second key made apart, where the older one stays. It never holds a password. A note is never replaced: it is written beside its place and put there in one step that fails when a note is there. That step sees only this device's copy of iCloud, so two devices that find no note can both write one; iCloud then keeps one in the place and turns the other into a double, such as `Keys/<salt> 2`.
3. The same visit seals this device's daily backups and its own file again with the new key. Each is written as a new file outside the folder, read back, and then put in the place of the old one in one step. An end at any moment leaves the old file or the new one, and the vault holds both keys until the end.
4. The old key counts in full until every device file that iCloud lists, this device's own included and also one that is still on its way, was read here and is sealed with the new key, and the note of the old key is sure of itself: iCloud says that it is iCloud's newest and that it has left this device, and iCloud made no double of it, here or in its list. When iCloud says nothing of either, the note is read and is not sure. A note that is here and is not iCloud's newest is fetched and not read, because iCloud may be about to put another device's note in its place. A device file sealed with a key that is not this device's shows that another device changed the same key and may have won, whatever the note says: iCloud can say that a note has left and has no double before its rename reaches this device. Only the files themselves prove that the two keys became one, and only when iCloud's list is complete. A device that turned iCloud off writes no more and holds nothing up. Nothing is settled in a visit that ends beside a device file that it did not read: one that came or that iCloud named meanwhile, or one of which iCloud names a newer one. That also counts for a file that says `off`, because the device may be on again. This is looked at at the end of the same visit that sealed this device's own file. From then on the old key is over. So is every earlier key of a device that connects anew with another one, that starts over, or that was left behind and connects with the new key, and every key that a Start Over set aside, by a file or a note. It stays in the vault for good, to read with, and is never sent. The person changed it because somebody may have seen it, so a file that it locks and that comes late, such as one of a lost device, has no say: no deletion, edit or removed device of it counts. What is missing here is brought from it, as Get My Items does, and nothing from a device that a person removed. A device that took another name since was not removed. Words and pictures of an item that is here or in the Trash here, which this device never saw, wait in the Trash for 30 days in an item of their own, because nobody reads a list of what stayed behind. All of it gets marks of this device: such a file is not believed about what anybody has seen. When its device takes the new key, its file counts in full again, the item gets its picture without a question, and the one in the Trash lets go of it, unless nothing of the picture is left in the item. While both have it, Delete for Good of one takes nothing from the other.

**Two devices that change it at the same time.** The note that iCloud keeps in its place wins, and a double never counts. It is the same rule on every device, because a device that sees no double trusts the note in the place, so another rule, such as the lowest salt, could pick another key than a device for which the old one is over. The other device reads that note with the old key, which it still holds, and follows the key it names as it follows any change made elsewhere: from iCloud Keychain by itself, or typed on its page. Its own new key stays beside it until its files are sealed again, and the key in use is "Not saved yet" once more. A device whose note in the place is sure of itself except for a double removes the double; until the double is gone from the folder and from iCloud's list, the old key counts in full on a device that changed it. After taking the other key, a device reads every device file again, since those that did not open with its own key may open now.

**Which key a device goes on with.** Forward, when a note says that the key it has was changed. Back, at most once for each run of changes that the person made on that device without taking another key in between: when a note about one of those keys names a key of another device, and a device file that is here has that one or one after it. The earliest such note decides, never the age, because everything after it was made on a key that was replaced already. A key that no device file here has is no reason to go back: its device is gone, and once all files have this device's key that is settled. When that device comes back after all, they are two keys in use. Nor does a device go back while another one here has the same key as it, unless its file, iCloud's newest, says `off`, or a device that was in a drawer for months would take back what everybody moved on from. Taking any key ends the run: what was lost before never counts again. So this always ends, whatever notes there are.

**Two devices on two keys** both say so, also when each can still read the other's file: the one with the newer key offers the older one with one touch, and the other one says to open TouchSafe there. Whether the other key is over here makes no difference: only a key that was replaced, by a note or a Start Over, asks nobody. A device whose own key was changed, to one that is nowhere here, asks for the newer key itself instead, because the other one can know that change and then offers nothing.

**A visit that is under way** when a person changes the key, connects or starts over ends at its next step, and another one begins with the key of now. Up to version 1.6.3 it went on and could write a note about the old key that names the old key itself. Such a note tells nobody anything and would hide the change, so it is the one note that is ever replaced, by the device that made the change.

**While something that would tell is awaited,** such as a note that iCloud names, nobody is asked about two keys. That lasts two minutes of looking, counted over locks as long as the app runs, and then a visit begins by itself and says it.

Photos keep their own keys and are not written again. Those keys are only in the vault and inside the files that are sealed with the Recovery Key. Exports have their own File Password, and the Access PIN belongs to its device. Neither changes.

**Other devices.** Each reads the note with the old key at its next visit. The note counts once the key it names is known to exist, see "Which Recovery Key connects a device"; until then the device goes on as before and asks for nothing. When the new key has arrived in iCloud Keychain, and the faces that were trusted for the old key are still enrolled, it takes the new one and seals its own file and daily backups again by itself. Without it, the device goes on with the old key, which the device that changed it can still read, and says "Another device uses a different Recovery Key." Its page, "Your Recovery Key was changed", takes only a key that came after the old one, so the old one is refused there. A device that missed two changes goes to the last key in one step when iCloud Keychain has it, and never takes one that was replaced itself; without the last one it is asked, and takes what the files at the top use. Nothing is erased that needs the answer of a device whose file cannot be read, as always.

## Deleting the iCloud copy

Added on 2026-12-19. iOS has no reliable menu to remove an app's hidden container, so the app does it. Settings, Turn Off iCloud, offers Keep the iCloud Copy (turning off as above) and Delete the iCloud Copy, which has a page of its own.

**When it may.** Only when no other device may still use the copy, judged as Settings, Devices judges them: every device the vault has heard of or that has a file at the top, except this one, those that were removed, and those whose own file, read in this visit, says `off`. A device without a file, or whose file is late, was replaced since the visit read it, has a newer one that iCloud names, locked with another Recovery Key or from a newer version, counts. The page lists those that count, with Remove and its usual question, and Check Again. It also refuses while a picture or file of this vault, in the list or in the Trash, is not on this device, because iCloud may hold its only other copy. The same while a file of this device, under the ID it has or an earlier one, is named by iCloud and was not read here as iCloud's newest, however long that takes. Another Apple Account, a Recovery Key that was set aside, or a list that is not complete refuse too.

**The order**, so that nothing on any device is lost:

1. A plain warning: everything TouchSafe keeps in iCloud is erased, daily backups, pictures, files and any Set Aside folders; the items here stay; other devices keep their own items but stop syncing. Then Face ID or Touch ID. Without it nothing changes.
2. One more whole visit, and the same check on what it read. A refusal changes nothing.
3. In one save the vault leaves iCloud as Turn Off does and notes `erasing`. From here on the vault and the photos on this device are never touched.
4. Everything in the app's folder in iCloud is erased: the `Not Put Back …` folders first, so that no device finds its own file there and writes it again; when one cannot go, the erase stops there and says so. Then the device files, then `History` and `Keys`, then the folders set aside, then anything this version does not know, and `Photos` last.
5. Only when nothing is left: every Recovery Key entry under `com.rapidcrush.touchsafe.recovery` in iCloud Keychain is removed, and `erasing` goes only when iCloud Keychain is asked again and every entry is known to be gone. A Keychain that gives no answer is never read as empty: an entry that it does not confirm gone counts as left, and without any list one counts as left. The page says how many device files, daily backups, pictures and files and folders were erased.

An end or a failure after step 3 leaves iCloud partly erased and the Recovery Key in iCloud Keychain, so whatever is left can still be opened. The vault still says `erasing`, also after a restart, and Settings offers Delete the Rest, which erases the rest without a new check: every device keeps its own copy of everything, so only what this device was checked for could be lost, and it was.

**A device that comes back.** A device whose own file had reached iCloud (`inCloud` in its vault), and that finds in a complete list no file of any device and nothing set aside, reads that as the copy being deleted, never as deletions of its items. It keeps every item, photo and Trash, writes, sends, shares and erases nothing there, turns iCloud off in one save and notes `gone`. Settings says "The iCloud copy was deleted", and turning iCloud on again finds nothing and makes a new Recovery Key, a new start that the others join as usual. When its own file is gone and no file of another device can be read, the list may still name files that were just erased, so it waits and writes nothing. Since the device files go before everything else of use, a device that comes back during step 4 stops as well. When it finds files there whose keys it never had, all of them here, somebody began another iCloud since, and it asks for that key.

## The Trash and the end of a photo

Deleted items wait 30 days, with their photos. A single photo that was removed or replaced waits there too and can be put back.

The days count from the date of the deletion. A device that still had the item counts from the moment it learned of the deletion, if that is later. A date from before TouchSafe existed, or more than two days ahead, is not believed and counts from now. Once the 30 days are over on a device, they stay over there until somebody changes the item or the photo, also when its clock was ahead and is corrected. Each device empties its own Trash only.

**After 30 days** the words of the item and the keys of its photos go from this device. Only the marks stay, without any content. So a device that was off for months still learns of the deletion and does not bring the item back.

The picture itself stays longer, on the device and in iCloud. Without its key nobody can open it there. It stays because another device may still want the photo and not have the picture yet. That another device has the picture is not enough: its file can be an old one, and then two devices could each erase theirs because of the other. Each device also says in its own file which pictures it is still missing. Nothing is decided by that.

A device erases its own file of the photo when every device it knows of has said in its file that

- it has heard of the deletion, with everything else that is known here about the photo
- and its own 30 days are over

This is the same as in iCloud, below. So a deleted photo takes up space on every device until the days are over on all of them.

The photo file in iCloud is erased when all of this is true:

- a person deleted it or its item, which its removal mark shows
- every device has heard of that, and its 30 days are over on all of them
- no daily backup needs it

A device that is known counts also when it has no file in iCloud right now, for example after all data there was deleted or after a change of the Apple Account. If one answer is missing or cannot be read, nothing is erased, and the next unlock looks again. That iCloud lists the photo is never reason enough, because the list can be an old one and the file can be damaged. Nobody waits for a device that was removed in Settings, or for a name that a device gave up. This erasing leaves no order for other devices.

**The list of photos deleted for good.** Only Delete for Good writes to it. Each device file has the IDs of those photos, without anything else about them. It is never shortened, also with iCloud off. A photo on it is not sent, kept or accepted again under that ID, and a device that sees its file in iCloud erases it.

**Delete for Good** asks once, names what will go, and then works in this order:

1. The photo IDs go on the list of photos deleted for good, and the item leaves the vault.
2. This device's daily backups are written again without the item. `vault.previous` becomes a copy of the vault as it is now, so a vault that is restored from it knows of the deletion.
3. This device's file is sent to iCloud.
4. The photo files are erased, here and in iCloud.

If the app ends in between, the next unlock goes on from there. With iCloud off, the steps that need it wait until it is on again. A vault that was never connected with iCloud has no daily backups, so there the photo files are erased at once. The other devices do the same for their copies when they are opened next. A change that the deleting device had not seen keeps the item, as everywhere else, with a warning that says which photos were deleted for good. If that change was putting the photo back or importing it, somebody wanted to keep it. The device that did it then seals the photo again under a new ID and key before it erases the old file. Any other device that kept or changed the photo after it was put back holds its picture until then. It seals the photo again itself only when the device that put it back has removed it, has no picture to seal, or is one that nobody waits for. A device without the picture gives up only for itself, never for another one. If two devices sealed the same photo again without knowing of each other, both copies stay, with a warning.

**Devices that are gone.** The file of a lost or sold device would hold photos in iCloud for good. Settings lists the devices, also those without a file in iCloud, and can remove one, with its file and daily backups. From then on no device waits for it, so only a device that is no longer used should be removed. A device never removes itself: the list offers it no Remove, and says that turning iCloud off stops its syncing.

Removing asks Face ID or Touch ID first, then a warning that says what happens, with Keep It as the first choice. For a device seen 3 days ago the warning reads: "It was used 3 days ago. If you still use it, keep it." and then "If TouchSafe opens on it again, it erases its items, pictures, files and Access PIN, unless something there never reached your other devices." A device that was never seen in iCloud gets the same words without the first sentence.

**A removal is a change.** It has a mark of the removing device, as any change has, and is written with what that device knew at that moment, its own mark included: `removed` in the vault and in the device file, a list that only grows and combines as a set. The removed name goes into `away` as before, so a version from before removals still stops waiting for it.

**A removed device that is used again** learns of it when it reads the files of the others, before it writes anything in iCloud and before it combines. It erases everything that TouchSafe keeps on it, and starts as new, only when nothing is lost by that:

- a removal names this device, or the name its Keychain remembers after an older vault was restored, and was made by another device. An earlier name of this device that was removed is no removal of the device.
- the removing device knew every change that this vault knows, made here or on any device: what the removal saw covers what this vault has seen. A device that changed anything after it was removed, or heard of a change that the remover had not, fails this.
- iCloud's list is complete, and every picture and file that this device holds is in it, was sent from here, and was found damaged by nobody. So the last picture stays in iCloud, and the rule below, that a picture goes only when every known device can spare it, still decides when it goes. Nothing that only this device holds is erased.

Then it writes, sends and erases nothing more in iCloud, and the app erases the vault folder in one step (it is moved aside and then erased, and what an end in the middle leaves is erased at the next start), every vault that was set aside beside it, the Access PIN and the Keychain note of its name. The Recovery Key in iCloud Keychain stays, because it belongs to every device, and so does the record of the trusted faces: without it any face added since could take the Recovery Key from iCloud Keychain untyped. The door says that this device was removed and erased, and iCloud is offered again as on a new device. Connected again, it is a new device with a new name and gets everything back from the others.

When the list is not complete, such a device writes nothing in iCloud and waits. When nothing would be lost is not true, it keeps everything, takes a new name before it writes anything in iCloud, and joins like a new device, as every removed device did before: what it has and what was changed there goes to the others.

Two devices that removed each other, or several in a ring, keep everything: each made a removal, a change, that the removal of itself did not know of. In any set of removals at least one removing device never erases itself, and every device that erases itself was removed by one that knew all it knew. Removing also takes the other's file away. When no device file is left in iCloud after that, both turn iCloud off as after a deleted iCloud copy, still keeping everything, and the person turns it on again on one of them.

**The name of a device.** Each device says what it calls itself, "iPhone" or the name of a Mac at first. Settings, Devices, can rename this device, a line of 1 to 40 characters. The name is stored with a count that goes up with each rename, `labels: { device: { name, count } }`, and the highest count wins on every device in any order; two names with the same count, which one device never makes, are settled by the larger name, as `names` always was. `names` is still written with the same name for versions before `labels`, which take the larger name and may show an older one. A device that takes a new name after an older vault was restored keeps the name the person gave it. A rename is no change of an item and makes no mark: it reaches the others with the next file of the device.

## Daily backups

A daily backup is small, since it has no photos. The price: it is not a complete backup by itself. It needs the `Photos` folder beside it, and the rule above keeps every photo that a daily backup names.

With every unlock, after the list is shown, the device looks into its own daily backups and takes out what was deleted for good. Reading 30 copies of 200 items takes about a second on a Mac, so nobody waits for it. Items in the list or in the Trash stay in them. It looks at the copies themselves and trusts no note that they are clean, because an older vault that was restored would bring an old note. Nothing that was deleted for good is erased before that.

It looks at `vault.previous` in the same way. If that still holds words or keys that were deleted for good, it becomes a copy of the vault as it is now. If it is damaged and can never be read, nobody can tell what is in it. So it is replaced as soon as anything was ever deleted for good, and left alone before that.

Opening a daily backup shows its items and puts chosen ones back. Their photos are downloaded and opened first, then the vault is written, as with a new photo. If a photo has been deleted for good since, the text comes back and the app says which photos do not. Each place where iCloud can have a photo is tried until one opens. The app waits half a minute, for all of them together, while one is not here, and not for one that is here and damaged. A damaged photo on this device gives way to a good one from iCloud, in one step, and stays when there is none. When a photo is not here and iCloud has no good copy, or has not brought one in that time, the app names it and asks: get the item without it, or cancel. Nothing changes before the answer, and a lock takes the question away. A photo that was only late keeps its place in the item and follows by itself when iCloud brings it. About one of which every copy is damaged the item says nothing. An entry that the vault still has stays as it was, so the photo is deleted nowhere by this, and it is shown again when a good copy comes. What happens during the wait counts: the item, the backup and each photo are looked at again before the vault is written, and a lock ends the wait.

When a device takes another Recovery Key, it writes its daily backups again with the new one.

## Export and import

An exported file is complete: one file with all text and photos, and a File Password of its own.

- It starts with the header `TouchSafe/export/1`, the salt and the encrypted list of items and photo entries. The sealed photo files follow, unchanged. Their keys are in the list.
- It is written and read piece by piece, so it has no 48 MB limit and does not need the memory for all photos at once.
- It is written to a temporary name, read back, checked and only then handed over. Nothing in it is unencrypted at any time.
- If a photo has not arrived on this device yet, the export waits for it or says by name what will not be in the file.
- An import checks the whole file first and changes nothing when a part is damaged. Items that are already here stay as they are. A photo that had been deleted for good gets a new ID and key, because a person asked for it again.

## Sharing a photo

Share hands the picture to the system's share sheet, on the Mac to its share menu, from memory, as a JPEG without location or camera details. TouchSafe writes no file for it unless the person asks for one: on the Mac with Save as a File…, on the iPhone with the sheet's Save to Files. That file is a plain JPEG in the place the person chooses, and the app warns first that it is not locked. For some targets iOS itself writes the open picture into the app's temporary folder and leaves it there. The app keeps nothing of its own in that folder and erases everything in it when sharing ends and at every lock, unlock and start. On the Mac the menu has every way that the system offers, the photo library too (decided on 2026-12-22): the person chooses, and such a picture is an ordinary, unprotected copy that iCloud Photos can carry to other devices. macOS takes the picture out of memory for all of them, so TouchSafe writes no file there. The menu, and the share sheet of the iPhone and iPad, show the app's sign and "Picture from TouchSafe" or "File from TouchSafe" in place of the picture, a page or a name, because on the Mac they lie in a window of the system that a screen recording can see. A file of an item goes from its decrypted copy in the temporary folder, which is erased when the chosen way is done, when the question is closed, and at a lock. A sending that has begun keeps the picture in memory until macOS reports its end, also over a lock. On the iPhone and iPad the share sheet offers Save Image and shared albums as well. The app may only add to the photo library and never read it. Copy is offered (on the Mac too, after the system's ways, and a Copy of the system is not shown there): the copy reaches nearby devices through the universal clipboard and is gone after 30 seconds, as for a copied number. The iPhone sheet's Copy is replaced, once it is done, by such a copy. What the receiving app does with a shared picture is out of our hands, and the app says so once.

## Files

Added on 2026-12-19. Every item can hold files of any kind besides its pictures, up to 50 MB each and as many as the person likes. A file is a photo entry like any other: its own sealed file with its own random key, the same waiting name, the same sending, combining, Trash, Delete for Good, daily backups, export and import. Everything on this page holds for it, with these differences:

- **Kept as it came.** Nothing in it is read, cleaned or changed. A picture from Files, the clipboard or a drop (JPEG, PNG, HEIC, TIFF, GIF, BMP, WebP) is drawn again as every picture is. Anything else is a file.
- **Its name and type are in the vault**, sealed with it, in the photo entry as `what: "file"`, `name` and `type`. They go with the key: once its 30 days are over, nothing about it is left but its marks. A name that came from another device is made safe before it names a file on the disk: no folders, no leading dot, at most 160 bytes.
- **Sealed in pieces.** `TouchSafe/file/1`, then for each piece of 1 MiB its AES-256-GCM sealed bytes and tag, under the file's own key. The nonce is the number of the piece, which is safe because that key seals that one file once. Each piece authenticates the header, the ID, its number and whether it is the last, so a piece cannot be moved, left out or cut off, and the file does not open under another ID. So every check reads one piece at a time: an export of 500 MB of files takes about 70 MB of memory.
- **It has no side.** It is saved as Other and the form offers no side for it.
- **Opening and sharing need a real file.** Apple's viewer and the share sheet are handed a decrypted copy in a folder of its own (`TouchSafe-Open-…`) in the app's temporary folder, written for the owner alone and, on the iPhone and iPad, with complete file protection. It is erased when the viewer closes or sharing ends, and every copy at every lock, unlock and start. Nothing can be changed in the viewer. The share sheet has no Copy for a file: a whole file would stay on the clipboard for good.
- **Details inside a file** (its author, the place of a photo in a PDF) stay as they are, and the app does not warn about them.
- **Scanned pages are a file.** Pages from the camera become one PDF on the device, each page one cleaned picture and nothing else, and join the form as a file chosen from Files would. The scan stops offering pages before the PDF reaches the limit of a file.
- **One place erases every copy.** `AppModel.eraseCopies` runs at the start, at every unlock and at every lock: the viewer's and the share sheet's copies, a share or a card on its way out, whatever the system left in the temporary folder, and on the iPhone and iPad the Inbox where a share or a card arrives.

## Sharing with a person

Added on 2026-12-21, in place of Share Entry. One item for a person in People, see "Sharing with a person" in the README, `Core/PeopleShare.swift` and `Core/ShareFile.swift`. It leaves the photo rules above untouched:

- **Sending reads, it never changes.** The item's words as kept, unknown fields included, and the chosen pictures and files are read into memory and sealed into one file: each picture and file is a part of its own, in raw bytes, under one content key that is sealed for every device of the receiver. Nothing in the vault, in iCloud or in a daily backup changes.
- **What stays behind** unless ticked: the notes, every protected field (the PIN, the Social Security number), and the pictures and files of a Social Security card. Anything protected that goes asks Face ID or Touch ID first.
- **At most 100 MB**, so that both devices can hold a share in memory. Files known to be larger together are refused before any is read, and a share file is refused by its size before it is read.
- **24 hours there, 5 minutes here.** A share says when it was made and until when it opens: 24 hours, and the receiving app refuses a file with a longer limit or none. Up to version 1.6.2 the limit was 5 minutes; those files keep it, and those versions refuse a longer one. The sender's own copy, and that of a card file, is erased when it was sent, when its page closes, after 5 minutes and at the lock. On the Mac, **Save as File…** writes the same sealed bytes where the person chooses; that copy is theirs, and the app never touches it again.
- **Receiving adds, it never replaces.** A new item with new IDs. Pictures are cleaned and sealed as any new ones, files kept as they came. People (`people.v1`, beside the vault) keep the IDs of shares that were added, and iCloud carries them, so the owner's other devices refuse the same share.

## With iCloud off

Everything above works on one device, without daily backups. Photos are only there, and deleting the app deletes them. Settings says so and offers iCloud or an export.

## Cost

- With a photo of about 2 MB, 100 photos take about 200 MB in iCloud and the same on each device. While iCloud keeps its own local copy, a device can need twice that. Handing that copy back after the upload is a later improvement, once measured. Deleted photos count until the days are over on every device.
- These numbers are estimates until real pictures are measured.

## To be proven on real devices

- Whether iOS writes a temporary file for the document scanner, the photo picker, the file importer or some share targets. After each action the app's folders are searched. If one leaves a picture there, that way in or out is changed.
- How old iCloud's "complete" list can be. A list that is too old can cost an upload, or erase a file in iCloud that a device still needs. That device sends it again if it has its own copy. If it has none yet, the others keep theirs until the days are over on every device.
- What iCloud does when two devices write the same photo again at the same time. The bytes are the same. Erasing covers renamed doubles of the same ID.
- Whether the Recovery Key in iCloud Keychain of the old Apple Account is gone when the account changes.
- The order in which the moves of a Start Over arrive on another device that was offline. No rule depends on it.
- On a device that has just signed in: when iCloud's list says that it is complete, when the first file is in the list, and when it is in the folder. The ten seconds before an empty list is believed were never measured.
- That moving files inside the container for a Start Over moves photos that are not downloaded yet without downloading them, and that other devices see the move as the files leaving the top and arriving in the new folder, not as files that were deleted.
- That erasing the container's folders also erases files that are not downloaded on this device, and that a file another device sent a moment before, which this device does not list yet, cannot survive Delete the iCloud Copy unnoticed. That device then finds the copy deleted and stops, keeping everything.
- How long iCloud's list goes on naming files that were erased. Until it stops, a device that comes back waits.
- That removing the Recovery Key entries reaches every device through iCloud Keychain.

## Known limits

- The text of an item has no history. An edit replaces what was there, apart from versions made apart. Earlier text is in a daily backup, if one was made.
- A device that stays off keeps its files, daily backups and Trash as they are until it is opened or removed. Until then, photos are not erased after 30 days, neither in iCloud nor on the other devices. They take up space there, without their keys. Delete for Good does not wait for it.
- A photo waits in iCloud until no daily backup needs it. Daily backups are made only on days with changes, so that can take long if little changes. Delete for Good is the quick way.
- A Mac that is restored as a whole, its Keychain included, learns only from iCloud that its vault is an older one. Other devices can take a change that was made there before iCloud was reached for an old one. An edit made there before its own newer file was read can carry the same mark as another edit in that file. Then one of the two goes in silence.
- One device alone, with its clock set a month ahead, empties its Trash early.
- A photo that was never sent before its only device was lost is gone.
- A deleted photo can be gone after 30 days although somebody put it back, if that was on a device without the picture that the others had never heard of.
- A device that was removed in Settings while it is still used can lose a photo: one that was deleted on another device more than 30 days before and that it never downloaded. Settings asks before it removes a device that was seen recently.
- A removed device that erases itself can take the only good copy of a picture whose copy in iCloud was damaged while no device downloaded it, so no file says so. A damage that a device found keeps it from erasing itself.
- A device whose vault was restored from before a removal that it made itself, and whose own file in iCloud is gone, no longer knows of that removal, so it could erase itself on a removal that did not know of its own.
- After an older vault was restored, the device does not know what was done there after that copy was made. If a photo was put back in that time and another device deleted it for good, the Put Back can be forgotten and the photo is gone. And a photo that was deleted long ago can come back as an entry whose picture is already erased.
- If the app ended just while it saved, and then an older vault is restored, an item can be in the Trash that should be in the list.
- A photo that was deleted for good and then sealed again can be removed before the change of a third device arrives. It then waits in the Trash for 30 days, without a warning, although that device had kept it.
- When a vault was set aside, the app no longer knows what was put back or kept only there. Such a photo can be gone from the app and from iCloud. The folder that was set aside is not erased.
- When a photo was deleted for good, and then removed again where it had been put back, a device that had kept it seals it again only if it has the picture. If no such device has it, the photo is gone.
- A folder that a Start Over set aside takes up space in iCloud for good. Nothing in the app removes it. Delete the iCloud Copy erases it with everything else.
- After a Start Over that ended with its device lost, a device that was left behind waits until a person turns iCloud off there and on again.
- Two devices can each begin a new copy while the other one's file is still on its way. Then there are two keys for a while, and one tap brings them together.
- After Get My Items the devices that wrote those items can be known here, and Settings lists them until they are removed.
- When Get My Items left something behind and this device then starts over, a device of the old key that connects later and had changed one of those items can raise a question, although only that device changed it.
- A version before 1.6.4 can still connect with a key that was replaced, until it is updated.
- Whoever has the Recovery Key and the files can open everything. Someone who controls the Apple Account and a trusted device can connect a device of their own.
- A photo that was exported, shared or still is in the photo library is outside this design.
- A device that turned iCloud off and on again, and of whose new file the iCloud of the deleting device has not heard yet, can be counted as off from its old file. Its iCloud files are then erased with the rest. Nothing on it is lost: it finds the copy deleted and stops.

## What comes from TouchOTP

Taken over: the Secure Enclave vault file, AES-256-GCM sealing, PBKDF2-HMAC-SHA256 with 1,200,000 rounds, one iCloud file per device, counters in place of clocks, the Recovery Key in iCloud Keychain, waiting for files that are still downloading, dates that are not believed, and the enrolled-face check.

Written new: how changes combine. TouchOTP lets one whole version win, which is right for accounts and wrong here.

Left behind: the separate Trash file, the clock file, the special marks for iCloud being off, joining of twins by setup key, the 4 MB limit on pictures in the Trash, and every rule for TouchOTP 1.4.
