<p align="center"><img src="docs/icon.png" width="128" alt="TouchSafe icon: a white card with a fingerprint on teal"></p>

<h1 align="center">TouchSafe</h1>

<p align="center">Your cards, IDs, accounts and files in one private place, opened by your face or your finger.<br>
<b>For iPhone, iPad and Mac.</b></p>

Most of us keep pictures of our cards and IDs wherever they landed: in the photo library, in notes, in mail, in a message we sent to ourselves. Then the moment comes. Someone at a counter asks for a passport number, a pharmacy wants the insurance card, a website wants the card's security code. We scroll through hundreds of photos while a line waits. And those same pictures sit in places other people come across, and they travel with the time and place they were taken.

TouchSafe keeps them in one place instead. Each card, bank account, license, passport, Social Security card, insurance card, vehicle or note has its numbers, a clear picture of the front and back, and any files that belong with it, such as a policy or a few scanned pages. It opens with Face ID or Touch ID, works without a connection, and is the same on your iPhone, your iPad and your Mac through your own iCloud. It is free and open source. There is no account to create, no server, no advertising and no tracking.

<p>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/iphone-list-dark.png"><img src="docs/screenshots/iphone-list.png" width="230" alt="The list on an iPhone, with items in groups, each with its front picture"></picture>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/iphone-card-dark.png"><img src="docs/screenshots/iphone-card.png" width="230" alt="A card's page, with its number covered except the last four digits, and Copy, Show and Share"></picture>
</p>

- **Opens only for you.** The vault is locked with a key that stays in the security chip of each device and opens only with Face ID or Touch ID, or with an Access PIN of your own when they cannot. The device passcode does not open it.
- **Found in a second.** Search by any word you remember. The full number and the codes stay covered until you touch **Show**.
- **One touch to copy.** A copied number can be pasted on your other nearby devices, and it is gone from the clipboard after 30 seconds.
- **Adding is pointing the camera.** TouchSafe asks for the front, then the back, takes the pictures by itself, straightens them and reads the numbers on the device. You confirm each value.
- **On all your devices.** Encrypted in your own iCloud, pictures included. Each device keeps its own copy, so a passport opens in airplane mode.
- **Nothing lost quietly.** A deleted item waits 30 days in TouchSafe's own Trash. When two devices changed the same item before they met, both versions are kept and you choose.
- **A backup that is yours.** One encrypted file with every item and picture, and a File Password of its own.

**Contents:** [Get it](#get-it) · [First start](#first-start) · [Add an item](#add-an-item) · [The list](#the-list-and-search) · [An item's page](#an-items-page) · [Sharing](#sharing-a-picture) · [Sharing with a person](#sharing-with-a-person) · [Pictures](#pictures) · [Files](#files) · [The Trash](#the-trash) · [iCloud](#icloud-and-your-other-devices) · [Two devices](#when-two-devices-changed-the-same-item) · [Backups](#backups-you-keep-yourself) · [Settings](#settings) · [Locking](#locking-and-covering) · [The Mac app](#the-mac-app) · [Updates](#updates) · [The iPad](#the-ipad) · [Troubleshooting](#troubleshooting) · [Build it yourself](#build-it-yourself) · [Testing](#testing) · [Security](#security-decisions) · [Known limits](#known-limits)

## Get it

TouchSafe is new. **The iPhone and iPad app is in private testing through TestFlight, and it cannot be downloaded yet.** It is not in the App Store. Today you can [build it yourself](#build-it-yourself) and try it in the iOS simulator with invented cards.

The Mac app is made as a disk image, signed with Rapid Crush, Inc.'s Developer ID and notarized by Apple. When a version is published, it is attached to a release on this project's [releases page](https://github.com/wilsonmattos/touchsafe/releases) as `TouchSafe-<version>.dmg`. If that page is empty, there is no public Mac download yet. A released copy [updates itself](#updates).

**What you need**

| Device | Needs |
| --- | --- |
| iPhone | iOS 18 or newer, a passcode, and Face ID or Touch ID |
| iPad | iPadOS 18 or newer, a passcode, and Face ID or Touch ID |
| Mac | macOS 15 or newer and Touch ID, built in or on a keyboard. The app runs on Apple silicon and on Intel |
| Sync | Optional. The same Apple Account on each device, with iCloud Drive and Passwords & Keychain turned on |

## First start

1. Open TouchSafe. It says what it keeps (cards, IDs, bank accounts and files, with their pictures) and that only you can open it, with Face ID (or Touch ID) or an Access PIN you choose.
2. Choose **Get Started** and use Face ID or Touch ID. That makes your vault, empty.
3. TouchSafe offers an [Access PIN](#the-access-pin) once, for when Face ID or Touch ID does not recognize you. Set one, or choose **Not Now**. It is in Settings at any time.
4. TouchSafe offers iCloud once. Choose **Not Now** to stay on this device, or see [iCloud](#icloud-and-your-other-devices). It is in Settings at any time.

<p>
<img src="docs/screenshots/iphone-first.png" width="230" alt="The first screen: cards, IDs, bank accounts and files with their pictures; only you can open them, with Face ID or an Access PIN you choose; no account and no server; and Get Started">
<img src="docs/screenshots/iphone-locked.png" width="230" alt="The locked app, with its sign, Your items are locked, and one Unlock button">
</p>

From then on the app opens to a locked screen with one **Unlock** button. When something is in the way, such as Face ID being off for TouchSafe, the screen says what and the button is the way out.

## Add an item

Touch **+** at the top of the list, or **Add** on an empty list, where it is the one button. TouchSafe asks what you want to add, in groups:

| Group | Kind | Fields |
| --- | --- | --- |
| Money | **Payment card** | Card name, number, expiration, security code, a second code, PIN, name on card, issuer phone, billing address, notes |
| | **Bank account** | Bank name, account holder, account type, account number, routing number for direct deposit, routing number for wires, SWIFT / BIC, IBAN, bank address, bank phone, notes |
| Identity | **Driver's license** | Title, license number, name, state, class, birth date, issued, expiration, address, notes |
| | **Passport** | Title, passport number, name, country, birth date, issued, expiration, issued by, notes |
| | **Social Security card** | Title, Social Security number, name, notes |
| | **Other identification** | Title, ID number, name, birth date, address, issued by, issued, expiration, PIN, notes |
| Health & memberships | **Insurance card** | Insurer, name, member number, group, plan, RxBIN, RxPCN, phone, notes |
| | **Membership card** | Organization, name, member number, expiration, phone, notes |
| Vehicles | **Vehicle** | Title (such as 2019 Honda CR-V), owner, plate, state, VIN, year, expiration, notes |
| Everything else | **Notes & files** | Title and notes, for short private things such as a gate code, and files such as a lease or scanned pages |

Every field may stay empty. An empty field takes no room on the item's page. Every kind has notes and **Pictures & files**.

<p>
<img src="docs/screenshots/iphone-empty.png" width="230" alt="An empty list: Nothing here yet, Add your first item, and one Add button">
<img src="docs/screenshots/iphone-add.png" width="230" alt="What do you want to add? with the kinds in groups: payment card and bank account under Money, then driver's license, passport, Social Security card and other identification under Identity">
</p>

<p>
<img src="docs/screenshots/iphone-scan.png" width="230" alt="The camera asking for the front of the card, side 1 of 2, with a frame, Take Picture, Cancel, Light and a button that turns the frame">
<img src="docs/screenshots/iphone-check.png" width="230" alt="Is this right? Each value read from the pictures beside the strip of the picture it came from, each with Change, and Yes, Save">
</p>

### Scan the front, then the back

A new item starts with its pictures. Choose **Scan Front and Back**. A passport asks for its photo page, a bank account for a check, a Social Security card for its front, and notes and files and a vehicle for pages, see [Scan pages](#scan-pages-into-one-pdf).

1. Lay the card on a table and fit it into the frame. The top says which side it wants, and **Side 1 of 2**. The frame turns by itself to the way the card lies, across or upright, and **Turn Frame** turns it by hand. A card that stands is drawn upright.
2. Hold still for a moment. TouchSafe takes the picture by itself when the card is in view and sharp. A line under the title helps: move closer, show the whole card, too much glare, and so on. **Take Picture** takes it at once, and **Light** turns on the flashlight.
3. It says **Now turn it over**, and asks for the back the same way. **Skip Back** leaves it out.
4. If a picture may not be sharp, TouchSafe shows it and asks **Can you read everything?** Choose **Use This** or **Take Again**. If it found no clear edges, you cut the picture by hand.

The camera screen was made for a hand that is not steady: nothing has to stay still for long, and everything you touch is as large as a thumb. You can also choose **Photos** or **File** there, or leave the camera and use **Paste**.

### Scan pages into one PDF

**Scan Pages**, on the iPhone and iPad, takes paper of US letter or A4 size, upright or lying, one page after the other, and makes them one PDF file of the item, on the device. Notes and files and a vehicle start with it, and every other kind has it under **Add Picture or File**.

1. Lay the first page on a table and fit it into the frame. The top says **Page 1**. TouchSafe takes it by itself, or touch **Take Picture**. Paper without clear edges is kept as it lay in the frame.
2. **Add Page** keeps it and asks for the next one. **Done** keeps it and makes the file, named for the day, such as `Scan 2026-12-19.pdf`.
3. The file joins the item's [files](#files) and is saved with **Save**. A file is at most 50 MB, so **Add Page** goes away before the pages reach that.

### Each value is read, and you confirm it

TouchSafe reads the pictures on the device. Nothing is sent anywhere. While it reads, you can go on typing. It fills in what it finds and marks each value **Check this**:

- **Cards:** the bank's name, the number, the expiration, the name on the card, the security code and the issuer's phone. On an American Express card, the 4-digit code on the front and the 3-digit code on the back go into their own fields.
- **Passports:** from the two lines of letters and digits at the bottom of the photo page, each value with its check digit.
- **Driver's licenses:** from the barcode on the back of a United States or Canadian license.
- **Insurance and membership cards:** values that are printed after their names, such as Member ID or Group.

When you touch **Save**, the page **Is this right?** shows each value beside the strip of the picture it was read from. **Change** fixes one, and **Yes, Save** saves. Nothing that was read is saved before you have seen it. If a card number's last digit does not fit the others, TouchSafe says so. You can still save it.

If nothing could be read, TouchSafe says so and you type. An item that was saved with pictures and empty fields offers **Read the Pictures** in its form.

### Other ways to add a picture or a file

Under **Add Picture or File** in the form:

- **Photos** picks a picture from your library. The original stays there, and TouchSafe says so.
- **Files** picks a picture or any other file from Files.
- **Paste** takes a picture or a file you copied.
- **The camera** scans again, as at the start.
- **Scan Pages** scans paper into one PDF file, see [Scan pages](#scan-pages-into-one-pdf).

On the iPad you can also drop a file onto the form, and on the Mac onto the window.

A picture may show the table around the card, so TouchSafe opens the cut screen first. See [Pictures](#pictures). Any other file is kept as it is, see [Files](#files).

### Typing

Type what you like, in any order. The number and the codes are covered as soon as you go on to the next field, and **Show** brings one back to change it. A PIN and a Social Security number ask for Face ID or Touch ID before **Show** brings them back. Dates take digits only and the slash comes by itself. **Add a Second Code** appears for cards that have one. A form keeps what you typed when TouchSafe locks, so you can look something up in another app and come back. **Cancel** asks before it throws typed work away.

## The list and search

The list shows **Cards**, **Bank accounts**, **Documents**, **Vehicles** and **Notes & files**, each item with its front picture, or with a small drawing when it has none. A Social Security card always shows its drawing. A card and a bank account show the last four digits of their number, and other items show when they expire. Anything that has expired says so in the list and on its page.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/mac-search-dark.png"><img src="docs/screenshots/mac-search.png" width="640" alt="The Mac app with two search pills, harbor and juniper, with a small gray or between them, and pa still being typed; the list shows the four items that fit any of them"></picture>

Type in the search field (**Search your items** on the iPhone and iPad). It finds a title, the kind, a name, an insurer, an organization, an issuer, a country, a state, a plan, an account type, a plate, a year, notes, and the last four digits of a card or an account. It never finds a full number, a code, a PIN or a Social Security number.

**Search with pills.** Words with spaces between them must all fit, so `blue health` finds items that have both. To look for several things at once, type one, then a comma or **Return**, and it becomes a pill. The list shows what fits **any** pill, or the text you are still typing, and a small gray **or** stands between the pills. Items that fit more pills come first. Touch a pill to take it off. The **✕** at the right end of the field empties the text and every pill at once.

## An item's page

Touch an item to open it.

- **The number** is covered except its last four digits. **Show** uncovers the number and every code, in large digits in groups. **Cover** covers them again, and so does anything else: going back, opening a picture, sharing, locking. VoiceOver says "covered" and never reads a covered value.
- **Copy** copies the number without spaces, as websites want it, and a card number without its dashes, too. A vehicle's main button, **Copy VIN**, copies its VIN, and the main button of notes and files copies the notes.
- **Every value is its own button.** Touch the expiration, a code, the name or the phone to copy just that one. A covered code is copied without being uncovered.
- **A PIN** stands on a row of its own, or beside a code. It is always covered with the same four dots, whatever its length. Touching it asks for Face ID or Touch ID every time, also while TouchSafe is open, and shows it for ten seconds with a ring that counts down. It is never copied, searched or read from a picture.
- **A Social Security number** is protected the same way, and the picture of its card is blurred with a lock until Face ID or Touch ID. **Copy** asks first and copies in one step, like any copied value. **Share** asks first, too.
- **A bank account** shows its type and the last four digits of its account number, then the routing numbers for direct deposit and for wires beside each other (once when they are the same), SWIFT and IBAN when there are any, the bank address and the bank phone.
- **Call the issuer.** On an iPhone, touching the phone number calls it, and the copy button beside it copies it. A number with words in it, such as "ext 5", is only copied, so nobody else is called by mistake. The iPad and the Mac copy it.
- **Pictures & files** shows the pictures whole and each file as a tile with its name and size. Touch a picture to fill the screen, or a file to open it in Apple's viewer.
- **Edit** at the top changes it, and **Delete** at the bottom moves it to the [Trash](#the-trash).

<p>
<img src="docs/screenshots/iphone-amex.png" width="230" alt="An American Express card's page, with its 4-digit code (front), 3-digit code (back) and PIN covered with four dots each, a Face ID sign on the PIN, and its issuer phone with a call button and a copy button">
<img src="docs/screenshots/iphone-pin-shown.png" width="230" alt="The same page after Show on the PIN and Face ID: the PIN is shown for a few seconds with a ring that counts down, and the other values stay covered">
<img src="docs/screenshots/iphone-passport.png" width="230" alt="A passport's page, with the passport number covered and the photo page as its picture">
</p>

<p>
<img src="docs/screenshots/iphone-bank.png" width="230" alt="A bank account's page: its type, the last four digits of the account number, the two routing numbers, the bank address and phone, and the picture of a check">
<img src="docs/screenshots/iphone-ssn.png" width="230" alt="A Social Security card's page: its picture blurred with a lock, the number covered with dots, and Show and Copy marked with the Face ID sign">
<img src="docs/screenshots/iphone-files.png" width="230" alt="An item's page with its pictures and a PDF file as a tile with its name and size">
</p>

**Copying.** A copied value can be pasted on your other devices nearby, through Apple's Universal Clipboard. They must be signed in to the same Apple Account, with Bluetooth, Wi-Fi and Handoff on. See [what Apple says both devices need](https://support.apple.com/102430). The device you copied on removes the copy after 30 seconds. TouchSafe cannot clear it on the other device, where the system decides how long it stays. The copy carries the marks that ask clipboard managers not to record it.

## Sharing a picture

**Share** on an item's page sends a picture to a person or an app. With several pictures it asks which. The first time, it tells you plainly that whoever gets the picture keeps a copy that TouchSafe cannot take back or cover.

<img src="docs/screenshots/iphone-share.png" width="230" alt="The picture leaves TouchSafe: the app or person you choose gets a copy to keep, with Cancel and Share">

- The picture goes out as a JPEG without the place, the camera or the date. Its name says what it is, such as "Card front", and not whose.
- **iPhone and iPad:** the system's share sheet opens with everything it offers for a picture, **Save Image** and shared albums too. A picture that you save to your photo library is an ordinary, unprotected picture there, and iCloud Photos can carry it to your other devices. TouchSafe can only add it and never sees your photo library. The sheet's **Copy** is replaced by a copy that reaches your nearby devices and is gone after 30 seconds, like a copied number. **Save to Files** writes a plain picture in the place you choose.
- **Mac:** the system's share menu opens with everything it offers for a picture: AirDrop, Messages, Mail, Notes, **Add to Photos** and more. After that come two ways of TouchSafe's own: **Copy**, which reaches your nearby devices and is gone after 30 seconds, and **Save as a File…**, which says first that the file is not locked. A picture that you add to Photos is an ordinary, unprotected picture there, and iCloud Photos can carry it to your other devices.

TouchSafe writes no file of its own for sharing. For some apps iOS itself writes the picture into TouchSafe's temporary folder. TouchSafe erases everything there when sharing ends, and at every lock, unlock and start. What the receiving app does with the picture is out of TouchSafe's hands.

## Sharing with a person

**Share via TouchSafe**, below the details on an item's page, gives a whole item to somebody in your **People**, such as a family member, so they do not have to scan or type it again. It works on the iPhone, the iPad and the Mac, in either direction. Only their devices can open what you send, and only for 24 hours.

**People** (Settings → Sharing → People) is the list of people you share with, and **Your Name** is the name they see on your card. A person is added only from their card:

- **Together.** **Show My Code** shows your card as a QR code; they choose **Scan Their Code** in TouchSafe on their iPhone or iPad. Being there is the proof, so no words are needed. A Mac shows its code, and is added by an iPhone or iPad that scans it.
- **Apart.** **Send My Card** sends your card as a file, any way you like, and shows 6 words. Call them: their TouchSafe shows the same 6 words when they open your card, and they add you only if every word is the same. **Send Your Card Back** on their side sends their card to you; then both screens show 6 words made from both cards, and one call checks you both. The card's file on your device is temporary: it is erased when it was sent, when the page closes, after 5 minutes and at the lock. **Send Again** makes a new one.

A name you give a person is only yours: a new card from them never changes it. A newer card signed by one of their devices that you already trust updates them without words. **Remove** takes a person out; items you shared before stay with them.

Sending an item:

1. **What goes.** The kind, the title and the numbers always go. Pictures and files go unless you take them out. The **notes**, a **PIN** and a **Social Security number** stay behind unless you tick them, and so do the pictures and files of a Social Security card, which show its number. Whatever protected goes along asks for Face ID or Touch ID first.
2. **Who gets it.** Touch a person. TouchSafe seals the item into one file, `TouchSafe Share.touchsafe-share`, for every device of that person, and the system's share sheet opens, on the Mac its share menu, where **Save as File…** comes after the system's ways. Closed by mistake, the menu opens again with **Choose How to Send**. Your own copy of that file is temporary: it is erased when it was sent, when the page closes, after 5 minutes and at the lock, and the page counts that down.
3. **On their side.** They open the file in TouchSafe. From AirDrop it lands in Downloads (in Files on an iPhone or iPad): one touch there, or a double-click on a Mac, opens it. A file in Files on an iPhone or iPad opens the same way, and so does one from Messages, Mail or Finder on a Mac. **In Messages on an iPhone or iPad, save it to Files first:** touch and hold the file, tap **More**, choose **Save to Files**, then tap the file in the Files app. Tapping the file in Messages, or choosing TouchSafe in the share sheet there, does not open it. TouchSafe shows who sent it, what kind of item it is, its title and how many pictures it has. Its values and pictures show once they touch **Add Item**, which adds it as a new item. Nothing they already have is changed or replaced.

**Save it as a file.** On the Mac, **Send My Card**, **Send Your Card Back** and **Share via TouchSafe** also have **Save as File…** in the share menu. It saves the file in a folder you choose, so you can send it any other way. On an iPhone or iPad, **Save to Files** in the share sheet does the same. That file is yours: TouchSafe never deletes it.

- A share opens once, on all of their devices: a second device refuses it once iCloud has told it. Sharing the same item again makes a new share.
- A share opens only until 24 hours after it was made, with 2 minutes of slack for clocks. A later one says **This share has expired**. TouchSafe on their device keeps this deadline, by that device's clock. It is not a lock inside the file: encryption is what keeps everybody else out.
- The time limit is not an undo. A share you have sent cannot be taken back: for those 24 hours they can add the item, even if you change your mind.
- They need TouchSafe 1.6.3 or newer. An older version refuses a new share and says it was changed. A share from an older version still opens for its own 5 minutes.
- A share from somebody who is not in their People shows "Unknown sender" with the key that signed it, and adds only the item. A share never adds its sender to People, and never offers to.
- A share is at most 100 MB, pictures and files together, so both devices can hold it in memory. When the files of an item are larger, TouchSafe says so before it reads them: take the files out, and share them one at a time with **Share**.
- The keys of sharing are made on first use in each device's Secure Enclave and never leave it. Sharing is not offered where that cannot work, such as a build from source without its entitlements.

## Pictures

In a form, each picture is a tile that says its side and whether it is saved or new. A side that is still missing is an empty tile that starts the camera.

<img src="docs/screenshots/iphone-pictures.png" width="230" alt="The pictures and files of a card in its form, front and back as tiles marked Saved, each with a button for more, and Add Picture or File below">

Touch a tile for what you can do with it:

- **Front, Back or Other:** which side it shows. A passport's picture is its photo page.
- **Retake Front** or **Retake Back** opens the camera for that side.
- **Turn or Cut**, for a new picture before it is saved: turn it, drag the corners to cut it, or use the whole picture. **As It Was Taken** shows the picture before TouchSafe cleaned it, and **Back to the Clean Picture** returns.
- **Remove Picture.** A saved one stays faint in the form, marked "Goes when you save", and one touch keeps it.

A picture that fills the screen can be made **Larger** or **Smaller**, turned, shared or closed.

**How a picture is kept.** Wherever it comes from, TouchSafe draws it again as a new JPEG, upright, at most 3000 pixels on its longest side. That leaves out the place, the camera and the date. Where the edge of a card is certain, the table around it is cut away and a shadow across it is evened out. Its round corners are drawn when it is shown, not cut into the file. Print on the card is never changed.

**On a device that has not received a picture yet,** its place on the page says **Downloading**, **Not on this iPhone yet** or **Offline**. TouchSafe never calls a picture missing just because it has not arrived.

## Files

Every item of every kind can keep files besides its pictures: a PDF of a policy, a lease, [scanned pages](#scan-pages-into-one-pdf), a spreadsheet, any kind of file up to 50 MB each, as many as you like. A file is kept exactly as it came, under its own name. Pictures (JPEG, PNG, HEIC and the like) are drawn again like every other picture, so they leave their place, camera and date behind.

- **On the page** a file is a tile with a sign for its kind, its name and its size. Touch it to open it in Apple's viewer. Nothing in it can be changed there.
- **In the form** touch a file's tile for **Remove File**. A saved one stays faint until you save, and one touch keeps it.
- **Share** sends one file at a time under its own name. On the iPhone and iPad the share sheet has no **Copy** for a file, because a whole file would stay on the clipboard. **Save to Files** writes a plain copy where you choose. On the Mac the system's share menu opens, with **Save as a File…** after its ways and without a **Copy**.
- **Stored like a picture.** Each file is sealed with a key of its own, synced through iCloud, goes into the Trash for 30 days, into your exported backups and back, and Delete for Good erases it.

To open or share a file, TouchSafe has to hand Apple's viewer or the other app a real file. So it puts a decrypted copy into its own temporary folder and erases it as soon as the viewer closes or sharing ends, and again at every lock, unlock and start. A file goes along with [Sharing with a person](#sharing-with-a-person) too, sealed. Details inside a file, such as who wrote it or where a photo in it was taken, stay as they are.

## The Trash

**Delete** on an item's page, or in its form, asks first and then moves it to TouchSafe's own Trash, with its pictures. A **Put Back** button waits at the bottom of the screen until you go on to something else. A single picture that you removed or replaced waits in the Trash too.

<img src="docs/screenshots/iphone-trash.png" width="230" alt="The Trash, with three items and their days left, a back picture of Harbor Bank, and Empty the Trash">

Open the Trash from the bottom of the list. Each item says how many of its 30 days are left. Touch one to read it, then **Put Back** or **Delete for Good**. **Empty the Trash** erases all of them, after asking. After 30 days an item is gone for good, the next time TouchSafe is opened. The Trash has nothing to do with the Trash of your Mac. With iCloud on, your devices share it: delete on the iPhone, put back on the Mac.

**What "for good" means.** **Delete for Good** asks once and names what will go. Then the words of the item and the keys of its pictures leave this device, TouchSafe takes the item out of this device's daily backups, and the picture files are erased here and in iCloud. If TouchSafe ends halfway, the next unlock finishes it. Copies can still be in these places:

| Place | Until when |
| --- | --- |
| Your other devices | TouchSafe is opened there, and they do the same |
| A device with iCloud turned off | You delete it there too |
| The daily backups of your other devices | Those devices are opened and take it out |
| Files you exported | You delete them. The question says so |
| A picture you shared, saved as a file, or still have in your photo library | You delete it there |

If a device changed the item before it heard of the deletion, the item comes back in the list with a question, as everywhere else: somebody wanted to keep it.

## iCloud and your other devices

iCloud is optional. Without it, TouchSafe works on one device, and Settings reminds you that your items are only there.

**On your first device**

1. Open **Settings** and choose **Use iCloud**, then **Turn On**.
2. TouchSafe shows your **Recovery Key**. Write it down or put it in a password manager, then choose **Saved**. Until you do, Settings says **Not saved yet**.

The Recovery Key opens your items on a new device and after Face ID or Touch ID was changed. It is not your Apple password. Only a key that was just made is shown at once. In **Settings → Recovery Key**, **Show Recovery Key** and **Copy** ask for Face ID or Touch ID every time, also while TouchSafe is open. Without it nobody can open your items when all your devices are lost, not even you.

**On each other device**

1. Install TouchSafe with the same Apple Account, and open it.
2. TouchSafe looks in iCloud by itself. When it finds your items and the Recovery Key has arrived through iCloud Keychain, one touch on **Connect** is enough. Otherwise type the Recovery Key once. Your other device shows it in **Settings → Recovery Key**.

<p>
<img src="docs/screenshots/mac-icloud.png" width="420" alt="Settings on the Mac: Look, Unlock with the Access PIN, and iCloud is on with the last change from another device, Recovery Key not saved yet, Devices and Daily Backups">
<img src="docs/screenshots/mac-devices.png" width="420" alt="Devices: this Mac with Rename and a line that turning iCloud off stops its syncing, then an iPad last used Dec 18 and another Mac, each with Remove">
</p>

**Good to know**

- Everything is encrypted on the device before it reaches iCloud: the text with the Recovery Key, and each picture with a key of its own. Apple can see how many files there are, how large they are and when they changed, but not what is in them.
- The files are in TouchSafe's own iCloud container, which iCloud Drive does not show as a folder, so nobody deletes one there by accident. To remove them, use [Delete the iCloud Copy](#delete-the-icloud-copy).
- Every device keeps its own copy of everything, pictures included, and opens without a connection. Trouble with iCloud never keeps TouchSafe from opening or saving.
- Text arrives first and pictures right behind. Each picture is uploaded once, whatever you change later.
- Settings shows when a change from another device last arrived, and says **Not sent to iCloud yet** while a change made here is still on its way.
- **Devices** lists every device, with when it was last used. **Rename** gives this device a name of your own, such as Kitchen iPad, and your other devices show it once its file reaches them. **Remove** takes away one that you no longer use, such as a phone you sold: TouchSafe asks for Face ID or Touch ID first, then says when it was last used and what happens, and asks once more. A removed device stops syncing, and its file and daily backups go from iCloud. If TouchSafe is opened on it again, it erases everything TouchSafe keeps there (items, pictures, files and its Access PIN) and starts as new, so it can be connected again with the Recovery Key. It does so only when nothing is lost by it: if it holds a change that never reached the device that removed it, or a picture that is not in iCloud, it keeps everything and joins again as a new device. This device is not offered for removal; to stop syncing it, turn iCloud off.
- **Daily Backups** keeps one backup for each day with changes, the newest 30 of each device. Open one to bring an item back. They hold the text, and they name the pictures, which stay in iCloud as long as a backup needs them.
- **Turn Off iCloud** stops sending and receiving on this device, and offers two choices. **Keep the iCloud Copy** leaves what is in iCloud for your other devices; it asks for Face ID or Touch ID first, and without it iCloud stays on. **Delete the iCloud Copy** erases it, see [below](#delete-the-icloud-copy). Either way your items stay here.
- If you sign in with another Apple Account, TouchSafe reads, sends and erases nothing in either iCloud until you decide.
- If two devices each made a Recovery Key before they found each other, Settings offers **Connect Your Other Device**. They then share the older key, and nothing is lost.
- You can [change the Recovery Key](#change-the-recovery-key) when you want a new one, and [start over in iCloud](#if-you-lost-your-recovery-key) when you lost it.

**Where your items are**

| Place | What | Locked with |
| --- | --- | --- |
| The vault on each device | Every item, the key of each picture, and the Trash | A key in that device's security chip, opened by Face ID or Touch ID |
| The pictures and files on each device | Each picture and each file as its own file | Its own key, which is in the vault |
| This device's file in iCloud | What this device knows: items, picture and file keys, the Trash, and the name of the device | The Recovery Key |
| The pictures and files in iCloud | The same sealed bytes as on the device | Their own keys |
| Daily backups in iCloud | One small backup for each day with changes, the newest 30, without the Trash and without pictures | The Recovery Key |

### Change the Recovery Key

A connected device can make a new Recovery Key at any time, for example when somebody may have seen the old one. Open **Settings → Recovery Key** and choose the quiet **Change Recovery Key** at the bottom.

<p>
<img src="docs/screenshots/iphone-recovery-key.png" width="230" alt="Your Recovery Key on an iPhone: the key in two rows, Copy, It is not your Apple password, Change Recovery Key, and Later and Saved">
<img src="docs/screenshots/mac-change-key.png" width="560" alt="On the Mac, Change the Recovery Key? A new key is made, the old one stops working at once, and a device that was off for a long time will ask for the new key, with Change Key and Cancel">
</p>

1. **The warning.** A new key is made, the old one stops working at once, and a device that was off for a long time will ask for the new key, so save it before you close the page. Choose **Change Key** or **Cancel**.
2. **Face ID or Touch ID.** Without it nothing changes.
3. **The new key** is shown at once, and Settings says **Not saved yet** until you choose **Saved**. Write it down or put it in a password manager.
4. **iCloud is sealed again.** The same visit to iCloud seals this device's file and its daily backups with the new key. Each is written as a new file, read back, and only then put in the place of the old one, so an interruption leaves the old file or the new one. The old key counts until all of this device's files are sealed with the new key and no other device's file in iCloud is still locked with the old one. After that it stays only in the locked vault of this device, to read a file of a lost device that comes late. Such a file can add an item that is missing here, and can delete or change nothing.

Pictures and files are not written again: each has its own key, which is kept inside the vault and inside the files that the Recovery Key seals. Exported backups keep their File Password, and each device keeps its Access PIN. None of them changes.

**What your other devices see.** Each one finds a short note in iCloud, sealed with the old key, that holds only a hint to the new one and no password. When the new key has arrived through iCloud Keychain and the faces and fingers that device trusts are unchanged, it takes the new key by itself and seals its own files again, and you type nothing. Otherwise it goes on with the old key, which the device that made the change can still read, and Settings offers **Type the New Recovery Key**. Its page, **Your Recovery Key was changed**, takes only a key that came after the old one, so the old one is refused there. The old key connects no new device either, also when it is still in iCloud Keychain. Nothing is erased that needs the answer of a device whose file cannot be read yet.

### If you lost your Recovery Key

When no device has it and a new device cannot open your files in iCloud, the page that asks for the key has a quiet **Start Over in iCloud** below it, under **Lost your Recovery Key?**. A device that is connected turns iCloud off first. Update TouchSafe on every device before you start over, because an older version can still use the old key.

<img src="docs/screenshots/mac-start-over.png" width="560" alt="On the Mac, Start over in iCloud? What is in iCloud now cannot be opened without the old Recovery Key, it is set aside and not erased, a device that still has the old key can still open its own items, and this Mac starts a new iCloud with a new Recovery Key, with Start Over and Cancel">

1. **The warning** says what happens: what is in iCloud cannot be opened without the old key, it is set aside and not erased, a device that still has the old key can still open its own items, and this device starts a new iCloud with a new Recovery Key and sends its items into it. Choose **Start Over** or **Cancel**.
2. **Face ID or Touch ID.** Without it nothing changes.
3. **Everything TouchSafe has in iCloud is set aside.** It is moved, unchanged, into a folder of its own in TouchSafe's container, named like `Set Aside 2026-12-19 15.30.12`. This device then connects with a new Recovery Key, shown at once and **Not saved yet** until you say it is kept, and sends all its items and pictures as the new iCloud. When a file cannot be moved, or TouchSafe locks before the new key is kept, everything goes back to where it was. A file that cannot go back stays in a folder named `Not Put Back`; nothing is erased. If TouchSafe was ended in the middle, open it on this device again and choose **Start Over in iCloud** once more, or **Turn On** when that is offered after a minute.

Pictures and files that an item still names are read from the folder that was set aside, and nothing else in it is ever read as anybody's iCloud again. It is never changed, and never erased by TouchSafe, not after 30 days and not by **Delete for Good** on any device. It takes up space in iCloud until you choose [Delete the iCloud Copy](#delete-the-icloud-copy).

**What your other devices see.** A device that still has the old key notices, at its next visit, that its key was set aside. It then reads, writes, sends and erases nothing in iCloud, so the two keys never mix. Its items, pictures and Trash stay as they are and it keeps working. Its page, **TouchSafe was started over**, asks for the new key, typed or from iCloud Keychain, and refuses the old one. Once connected, its items come together with the new iCloud as on any new device. If no device has a new key, for example because the one that started over was lost in the middle, turn iCloud off on this device and on again: then it begins the new iCloud itself.

### Delete the iCloud copy

TouchSafe can remove everything it keeps in your iCloud by itself, because iOS has no reliable place to do it for an app's hidden container.

1. On the device you keep, open **Settings → Turn Off iCloud** and choose **Delete the iCloud Copy**.
2. **The page** says what happens: everything TouchSafe keeps in iCloud is erased, the files of your devices, the daily backups, all pictures and files, and any **Set Aside** folders. Your items stay on this device. Your other devices keep their own items, but stop syncing.
3. **Only when no other device uses iCloud.** A device counts until it turned iCloud off itself (**Turn Off iCloud**, **Keep the iCloud Copy**, which tells the others) or was removed. The page lists each device that still counts: turn iCloud off there first, or **Remove** it here, with the usual question. It also waits for pictures and files of your items that have not arrived on this device yet, since iCloud may have the only other copy. Until then **Delete** stays unavailable. **Check Again** looks once more.
4. **Delete**, then **Face ID or Touch ID**. Without it nothing changes.
5. This device turns iCloud off first, as **Turn Off iCloud** does. Then everything in iCloud is erased, the device files first and the pictures last, and then the Recovery Key in iCloud Keychain. The page says how much was erased.

Your vault, your pictures and files on this device, the Access PIN and any exported backups are not touched. If something cannot be erased, the page says so, nothing on this device changes, the Recovery Key stays in iCloud Keychain, and Settings offers **Delete the Rest**, also after the app was closed in between.

**A device that comes back later** with iCloud on and finds nothing there keeps every item, picture and file, and erases and sends nothing. It turns iCloud off by itself and says **The iCloud copy was deleted**. **Use iCloud** then begins a new iCloud copy with a new Recovery Key, and other devices join it as usual. The same happens when TouchSafe's data was deleted in your iCloud settings.

## When two devices changed the same item

If you change an item on the iPhone while the Mac is off, and change it on the Mac too before it hears of the first change, TouchSafe keeps both. The item gets a sign in the list and the line **Changed on two devices. Choose what to keep.**

<img src="docs/screenshots/iphone-choose.png" width="230" alt="Choose What to Keep: the text from the iPad and from this iPhone side by side, each with Keep this, and what is the same in both below">

- **Choose What to Keep** shows the versions side by side, each with the device it came from. You pick one text. Of the pictures, you keep those of one side, the other, or all.
- What you do not keep waits in the Trash for 30 days, as an item of its own, and can be put back.
- Until you choose, the item works as usual. You can open, copy and edit it.
- No question comes when the changes fit together: text changed on one device and a picture added on another, or the same text typed on both.
- An item deleted on one device and changed on another stays in the list, with the question.

## Backups you keep yourself

An exported file is a complete copy outside iCloud: every item and every picture, with a File Password of its own.

1. Open **Settings** and choose **Export**.
2. Choose a File Password of at least 12 characters, twice. It cannot be your Recovery Key, so that whoever finds one cannot open both.
3. Choose **Export**. TouchSafe asks for Face ID or Touch ID, every time. Then it writes the file, reads it back and checks it, and says what it holds. Then **Save the File** to a place you choose, best not only on this device.

The file ends in `.touchsafe`. What is in the Trash is not in it. It is a snapshot, so make a new one now and then. If a picture has not arrived on this device yet, the file says which ones it does not hold.

To use it, choose **Import** in Settings on any device with TouchSafe, pick the file and enter its File Password. A damaged file is refused and nothing changes. Items that are already here stay as they are. TouchSafe then says how many items and pictures came in.

## Settings

Touch the gear at the top of the list.

**Face ID or Touch ID in Settings.** Settings opens only while TouchSafe is open, so opening it asks for nothing, and no page asks while Settings stays open, also when your Access PIN opened TouchSafe. Ten actions still ask once each, every time, and never take the Access PIN instead: Show, Copy and Change Recovery Key, Change Access PIN (setting a first PIN counts), Turn Off Access PIN, Export, Remove a device, Start Over in iCloud, Delete the iCloud Copy (at **Delete**, including **Delete the Rest**) and Turn Off iCloud. Sleep, a locked screen, the screen saver, leaving the app on an iPhone or iPad, and 180 seconds without use lock TouchSafe and close Settings, and anything typed or shown there is forgotten: a Recovery Key, a File Password, a PIN. On the Mac, clicking away to another app closes the open page of Settings and forgets what was typed or shown there; the Settings list stays.

| Setting | What it does |
| --- | --- |
| **Look** | Match System, Light or Dark |
| **Unlock** | **Access PIN**: set one, change it or turn it off |
| **iCloud** | **Use iCloud** while it is off. Once it is on: whether everything was sent, when a change last arrived, **Recovery Key** (with **Change Recovery Key**), **Devices**, **Daily Backups** and **Turn Off iCloud** (keep or delete the iCloud copy) |
| **Backup** | **Export** one encrypted file with everything, and **Import** one |
| **Text** | On the Mac, the size of all text in TouchSafe |
| **Updates** | Only in a released copy of the Mac app, see [Updates](#updates). **Check for updates automatically**: on at first, looks on GitHub about once a day; with it off, TouchSafe looks only when you ask. **Install updates automatically**: off at first, installs a new version while you are away from your Mac, and needs the switch above. **Check Now** looks right away |
| **About** | The version and build number, such as 1.5.0 (2026121902) |

## Locking and covering

- **Face ID or Touch ID opens TouchSafe,** and your [Access PIN](#the-access-pin) when they cannot. Nothing else does. If Face ID locks itself after too many tries, TouchSafe asks for the device passcode once, and then Face ID works again. The passcode alone never opens your items.
- **It locks** the moment you leave the app, and after three minutes without a touch.
- **It covers itself** in the app switcher, and while the screen is recorded, mirrored or shown elsewhere. Then it says why, and you go on where you were when that ends.
- **When the faces or fingers set up on the device change,** Face ID or Touch ID alone no longer opens it. TouchSafe asks once for your Recovery Key, or your Access PIN if you set one, and from then on trusts the new face or finger. Without iCloud there is no Recovery Key, so it waits one hour instead, also for the Access PIN. Someone who knows only your passcode could add their own face. With iCloud this stops them. Without iCloud it only delays them: after that hour TouchSafe trusts the new face. While TouchSafe is open, a face added in the meantime cannot show, copy, export or change anything that asks for Face ID, until TouchSafe was locked and opened again.
- **A vault that this device cannot open,** for example after moving to a new iPhone, is never deleted. **Start Again** sets it aside in a folder and begins with an empty one. Then connect iCloud or import a backup.

While TouchSafe is unlocked, the pictures of your items are in plain view, in the list and on their pages, sharp. Someone beside you can read what is printed on them. The number and the codes as text stay covered until **Show**.

### The Access PIN

An Access PIN is a second way in that you choose yourself, for the moments when Face ID or Touch ID does not recognize you or cannot be used, such as with a mask, in bright sun, with a wet finger, or on a Mac whose lid is closed. It is optional.

- **Set it** when TouchSafe offers it after **Get Started**, or at any time in **Settings → Access PIN**. It has at least 6 digits, and you may choose more. TouchSafe asks for Face ID or Touch ID once more before it keeps a new PIN. The same page changes it, or turns it off after Face ID or Touch ID.
- **Use it** on the locked screen: when Face ID or Touch ID did not open TouchSafe, choose **Use Access PIN**. Face ID or Touch ID stays the first way in.
- **Tries are limited.** After 5 wrong tries TouchSafe makes you wait 1 minute, then 5, 15 and 60 minutes. After 10 wrong tries the PIN is turned off until Face ID or Touch ID opens TouchSafe again. When the faces or fingers on the device changed, typing your Recovery Key opens it too. Any opening starts the count again. Deleting and reinstalling the app does not reset it.
- **It is not your iPhone passcode, and must not be.** Anyone who has watched you unlock your phone knows the passcode. That is why the passcode never opens TouchSafe, and why the Access PIN has to be a number of its own.
- **It also opens after the faces or fingers changed,** in place of the Recovery Key, because it already opens TouchSafe by itself when Face ID or Touch ID does not. A right PIN then trusts the new face or finger, as the Recovery Key does. Without iCloud the hour of waiting stays, also for the PIN. When Face ID or Touch ID is locked after too many tries, the PIN opens too.
- Each device has its own Access PIN. It is never sent to iCloud and never put in an export.

## The Mac app

The Mac app is a window with the list on the left and the open item on the right. It reads and writes the same vault format as the iPhone and shares the same iCloud.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/mac-card-dark.png"><img src="docs/screenshots/mac-card.png" width="640" alt="The Mac app: the list on the left, Harbor Bank open on the right with its number covered, Copy, Show and Share, its values and its pictures"></picture>

- **Just type.** Whatever you type goes into the search. Comma or Return makes a pill, Delete in an empty search takes the last pill off, and Return in an empty search opens the first item. The arrow keys move through the list.
- **Pictures:** drop one onto an item to add it there, or onto the window to start a new item. Paste one, choose **Picture or File…**, or take one with a nearby iPhone or iPad from the File menu or **Use iPhone Camera** in the form. The Mac has no guided scan.
- **Sharing** opens the system's own share menu, with Copy and Save as a File… after its ways.
- **Text size** is in Settings and in the View menu.
- **Locking:** TouchSafe locks at once when the Mac sleeps, its screen locks or turns off, the screen saver starts, another user takes over, or you close, hide or minimize the window. When another app comes to the front, TouchSafe only covers itself, so you can copy one value after another into a form elsewhere. One click brings it back. Three minutes without use lock it, also behind another app. The window also asks macOS to leave it out of screen sharing and screen recordings.
- **Clearing the clipboard:** macOS does not empty it by itself, so a second, very small run of TouchSafe does it after 30 seconds, also when you quit TouchSafe meanwhile. It leaves alone what another app copied since.

| Key | Does |
| --- | --- |
| ⌘N | Add an item |
| ⌘E | Edit the open item |
| ⌘S | Save the form |
| ⌘C | Copy the number of the open item, or the text you selected |
| ⌥⌘C | Copy the security code |
| ⌘R | Show or cover the number and codes |
| ⌘V | Paste a picture, or text in a field |
| ⌘O | Add a picture or a file |
| ⇧⌘S | Share a picture |
| ⌘⌫ | Delete the open item |
| ⌘F | Go to the search |
| ⌘L | Lock TouchSafe |
| ⌘+, ⌘−, ⌘0 | Larger, smaller or standard text |
| ⌘, | Settings |
| ← → | In a picture, the next or previous one |
| Esc | One step back: close what is in front, clear the search, or close the item |

The vault is in `~/Library/Application Support/TouchSafe`, readable only by your Mac user and left out of Time Machine.

### Updates

Released copies of the Mac app look for a new version when they first open and then about once a day. The iPhone and iPad app gets new versions through TestFlight.

- **When there is one,** nothing pops up. The TouchSafe icon in the Dock shows a badge, and the TouchSafe menu says **Update to** and the version. Choose that line to see a link to what is new and to install it. TouchSafe locks, closes, replaces itself and opens again, locked. Your items and settings stay.
- **To look now,** choose **Check for Updates…** in the TouchSafe menu, or **Check Now** in Settings.
- **To have updates install by themselves,** turn on **Install updates automatically** in Settings. TouchSafe downloads a new version and installs it once nobody has used the Mac for two minutes. If you quit it before that, it installs then, and you open it again yourself.
- **To turn it off,** turn off **Check for updates automatically** in Settings. TouchSafe then never looks by itself and downloads nothing by itself, and **Install updates automatically** goes off with it. **Check for Updates…** still works when you choose it. A version that was already downloaded is still installed when you quit TouchSafe.

An update never interrupts you. It waits while a form, a question, sharing, a page of sharing with a person, a file in the viewer, an export or an import is open, while a change is still on its way to iCloud, and while a copied value is waiting to be cleared.

Updates come from this project's [releases](https://github.com/wilsonmattos/touchsafe/releases) on GitHub. GitHub sees that a copy of TouchSafe asked, and the internet address it asked from. The request does not say which version you have, and nothing about you, your Mac or your items. TouchSafe installs only what is signed with the project's own update key. See [Security decisions](#security-decisions).

A copy that you [built yourself](#build-it-yourself) has no updater, and neither the menu nor Settings mention one.

## The iPad

The iPad app is the same app as the iPhone's. In a wide window the list stands beside the open item, and the page puts the pictures beside the values when the iPad lies on its side. It turns every way and works beside other apps. The camera needs the whole screen, so close the app beside TouchSafe to scan. Most iPads use Touch ID, which works the same as Face ID here. An iPad does not make phone calls, so it copies the number.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/ipad-card-dark.png"><img src="docs/screenshots/ipad-card.png" width="560" alt="The iPad: the list on the left and Harbor Bank open on the right"></picture>

## Easy to read and touch

- On the iPhone and iPad, everything you can touch is at least 52 points on its smaller side, and the main buttons are larger still.
- Every screen works at the largest text size. Numbers and buttons rearrange themselves instead of being cut off.
- VoiceOver names every button and reads a number digit by digit, in its groups. A covered value is called covered and never read aloud.
- TouchSafe follows the light or dark setting of the device, or keeps the one you choose in Settings. Its own colors include no red, so no text is red on dark or dark on red.

## Troubleshooting

| Problem | What to try |
| --- | --- |
| "Face ID is off for TouchSafe" | Turn it on in **Settings → Apps → TouchSafe** |
| "Face ID needs your passcode" | There were too many tries. Choose **Enter Passcode**, then Face ID works again |
| "This iPhone has no passcode" | Set a passcode and Face ID or Touch ID. TouchSafe needs both |
| "This iPhone cannot open your items" | This can happen after moving to a new device. Try once more. Then **Start Again**, and connect iCloud or import a backup. The old vault stays in a folder |
| It asks for the Recovery Key | Face ID or Touch ID was changed on this device. Your other devices show it in **Settings → Recovery Key** |
| "Your Recovery Key was changed" | The Recovery Key was changed on another device. Your items here are kept. Type the new key, which that device shows in **Settings → Recovery Key**, see [Change the Recovery Key](#change-the-recovery-key) |
| "TouchSafe was started over" | Another device started over in iCloud and set the old Recovery Key aside. Your items here are kept. Type the new key to connect. If no other device has one, turn iCloud off here and on again, see [If you lost your Recovery Key](#if-you-lost-your-recovery-key) |
| "A newer Recovery Key replaced this one" | Type the newer key if another device has it: it is in **Settings → Recovery Key** there. If nobody has it, choose **Get My Items**: the items that the old key still opens and that are missing here come into your list. It does not connect this device. When it says that iCloud has not brought some files, wait for them first: they may hold more. After that you can choose **Start Over in iCloud** |
| "iCloud has another Recovery Key" | The iCloud copy was begun again on another device, or this device was removed and the key was changed. Your items here are kept. Type the key that a connected device shows in **Settings → Recovery Key**, or turn iCloud off here and on again |
| TouchSafe asks for your newest Recovery Key | iCloud does not show yet which key is the newest, or it is not in iCloud Keychain. Wait a moment, or type the one that a connected device shows in **Settings → Recovery Key** |
| Nobody has the Recovery Key anymore | Choose **Start Over in iCloud** on the page that asks for it. What is in iCloud is set aside, not erased, and this device starts a new iCloud with its own items |
| "The iCloud copy was deleted" | Another device chose **Delete the iCloud Copy**, or TouchSafe's data was deleted in your iCloud settings. Your items here are kept. **Use iCloud** begins a new iCloud copy with a new Recovery Key |
| "Deleting the iCloud copy did not finish" | Part of it could not be erased. Nothing on this device changed. Choose **Delete the Rest** in **Settings** |
| **Delete** is not available on Delete the iCloud copy | Another device still uses iCloud, or a picture has not arrived here yet. The page says which. Turn iCloud off on that device, or **Remove** it, then **Check Again** |
| "Use Access PIN" is not there | Set an Access PIN in **Settings → Access PIN**. It is offered after Face ID or Touch ID did not open TouchSafe, and after they were changed, but not during the hour of waiting without iCloud |
| "The Access PIN is turned off" | There were 10 wrong tries. Open TouchSafe with Face ID or Touch ID once, and the PIN works again |
| A new device does not connect by itself | Check that it uses the same Apple Account with iCloud Drive and Passwords & Keychain on. Wait a minute, or type the Recovery Key |
| A picture says "Not on this iPhone yet" | The device that has it may still have to send it. Open TouchSafe there |
| The Mac app has no **Check for Updates…** | You built it yourself, or it is not a released copy. Install the [latest release](https://github.com/wilsonmattos/touchsafe/releases/latest) by hand |
| An update cannot be installed on the Mac | Move TouchSafe to **Applications** and open it from there, not from the disk image. Otherwise install the [latest release](https://github.com/wilsonmattos/touchsafe/releases/latest) by hand |
| The camera does not start | Allow the camera for TouchSafe in Settings, or choose a picture from Photos or a file. On an iPad, close the app beside TouchSafe |
| The picture is not found by the camera | A darker or lighter table helps. Or touch **Take Picture** and cut it by hand |
| Nothing was read from the pictures | Type the details. Reading needs sharp print. A license is read from the barcode on its back |
| "The last digit does not fit the others" | Compare the number with the card. You can still save it |
| The phone number does not call | Only an iPhone calls, and only a number without words in it. Copy it instead |
| "This share has expired" | Ask the sender to share it again; a share opens for 24 hours |
| "This share was changed" | Update to TouchSafe 1.6.3 or newer and open the file again. If it still says so, ask the sender to share it again |
| A card or share in Messages does not open on an iPhone or iPad | Save it to Files first: touch and hold the file, tap **More**, choose **Save to Files**, then tap it in the Files app |
| A copied value does not arrive on the Mac | See [what Apple says both devices need](https://support.apple.com/102430). Paste within 30 seconds |

Still stuck? [Open an issue](https://github.com/wilsonmattos/touchsafe/issues), and never include real card numbers, pictures of real documents, backup files or passwords.

### Remove TouchSafe

1. Make sure you have what you need from it, or [export a backup](#backups-you-keep-yourself).
2. On an iPhone or iPad, delete the app. Its vault and pictures on that device go with it. On a Mac, quit TouchSafe, move it to the Trash, and delete the folder `~/Library/Application Support/TouchSafe`.
3. With iCloud on, your encrypted files stay in iCloud for your other devices. To remove them as well, first choose **Settings → Turn Off iCloud → Delete the iCloud Copy** on the last device that uses it, see [Delete the iCloud copy](#delete-the-icloud-copy). This cannot be undone.

## Build it yourself

Everything below uses invented items only and needs no Apple Account and no signing. You need a Mac with macOS 15 or newer and Xcode 26 or newer, opened once so it can finish installing, with the iOS platform. TouchSafe is made with Xcode 27.2. It has no third-party code, except [Sparkle](#updates) in released copies of the Mac app, which a build of your own leaves out.

```bash
git clone https://github.com/wilsonmattos/touchsafe.git
cd touchsafe
bash test.sh                         # the logic of the app, on this Mac, without a phone
bash check.sh                        # builds the iPhone and Mac apps as they are released, unsigned, and checks the rules
bash Mac/test.sh                     # the Mac app's screens, drawn off the screen
bash iOS/sim.sh shot mixed list      # a picture of the iPhone app in the simulator, in .build/shots
bash iOS/sim.sh shot mixed item pad  # the same on the iPad
bash iOS/sim.sh stop                 # stops the simulators that sim.sh started
```

The scripts find Xcode in `/Applications/Xcode.app` by themselves. Set `DEVELOPER_DIR` to use another one. `sim.sh` uses the simulators called **iPhone Air** and **iPad Air 13-inch (M4)** and never opens a window. If your Xcode has none by that name, add one with that name in Xcode's **Devices and Simulators** window. The invented items and the screens it can show are listed at the top of `Core/DemoServices.swift`, such as `bash iOS/sim.sh shot trash bin dark` for the Trash in dark mode. `bash Mac/test.sh pictures <folder>` draws every screen of the Mac app, light and dark, into a folder.

**To run it on your own iPhone or iPad** you need a paid Apple Developer membership, because iCloud is not available to free accounts. The names in this project belong to the released app, so use your own:

1. Open `iOS/TouchSafe.xcodeproj` in Xcode. Choose your team and your own bundle identifier.
2. Create an iCloud container of your own. Put its name in `iOS/Config/TouchSafe.entitlements` and `Core/CloudSight.swift`, in place of `iCloud.com.rapidcrush.touchsafe`.
3. Change the Keychain group in `iOS/Config/TouchSafe.entitlements` to your bundle identifier.

**The Mac app** is built with the Swift compiler by `Mac/archive.sh`, not from an Xcode project. `bash Mac/archive.sh unsigned` builds it for Apple silicon and Intel and checks it, and keeps nothing. A copy that runs needs a signature: the vault key in the security chip, the Keychain and iCloud all need an app that is signed with a team's certificate and a provisioning profile for its own identifier and iCloud container. Change the names in `Mac/TouchSafe.entitlements`, `Mac/Info.plist` and `Mac/archive.sh` as above. There is no script yet that installs a self-built Mac app.

A build of your own has its own iCloud container, so it does not share items with the released app. Use an exported backup to move them. `iOS/archive.sh` and `Mac/archive.sh` without `unsigned` make the maintainer's signed builds and are not needed for this.

## Testing

How TouchSafe is checked, and what only a real device can show, is in [TESTING.md](TESTING.md). In short:

- `bash test.sh` runs every test of the logic, more than 300, in a scratch home folder of its own. No test reaches the real home folder, Keychain, iCloud, Face ID, Touch ID or the network. Each test name starts with a number, such as T-65, and `bash test.sh T-65` runs only those.
- `bash check.sh` checks the rules that no person should have to remember: no screen code in the logic, no network, no red, no log of a value, no em dash, no private words, no third-party package but the one pinned updater of the Mac app, demo cards never in a release build, one version and build number for all apps.
- `bash Mac/test.sh` runs the Mac app's window off the screen. `bash iOS/sim.sh test` taps through the iPhone app in the simulator, and `bash iOS/sim.sh test pad` the iPad app.
- `bash random.sh 100000` plays random histories of several devices with crashes, late files and restored vaults, and checks that no picture is lost that nobody deleted.

GitHub runs the logic tests, the rule checks and the Mac tests for every pull request.

## Security decisions

* **The vault.** Each device has one vault file. Its key comes from a P-256 key agreement with a private key that is made in the device's Secure Enclave and cannot leave it. HKDF-SHA256 turns that into the key for AES-256-GCM. The private key opens only for an enrolled face or finger (`.biometryAny` with `.privateKeyUsage`), with no passcode, password or Watch as another way in. A fresh LAContext asks once for each unlock. The app never sees face or finger data.
* **Pictures.** Each picture is its own file, sealed with AES-256-GCM under a random key of its own that is kept inside the vault. Its header and ID are sealed with it, so a picture moved into the place of another does not open. A picture is written once and never changed. No picture is ever written unencrypted by TouchSafe: no thumbnail, cache or temporary file. Small versions for the list live in memory only and are dropped at every lock.
* **Files on the device.** The vault folder is for your user alone and left out of device backups. A save writes a new file and replaces the old one in one step, so a crash leaves the last saved vault readable. A vault that cannot be opened is set aside, never deleted.
* **The Access PIN.** A second private key in the Secure Enclave (`.privateKeyUsage` with `.applicationPassword`, only while the device has a passcode) works only with the PIN, which TouchSafe hands to the chip through LAContext without asking anybody. The vault key is sealed to that key with a P-256 key agreement, HKDF-SHA256 and AES-256-GCM, and bound to this vault. Only the sealed key and the handle of the chip's key are kept, in this device's own Keychain, never the PIN or its length. So every guess has to go through this device's chip: a copied vault file or a copy of the Keychain cannot be guessed on another computer. The app counts each try in the Keychain before the chip sees it, and that count is what limits the tries. After the faces or fingers changed, a right PIN opens as the Recovery Key does and trusts the new ones for this vault only, never for taking the Recovery Key from iCloud Keychain untyped. Without iCloud the hour of waiting holds for the PIN too. Turning the PIN off erases its key.
* **iCloud.** Each device writes only its own file and reads the others. Those files and the daily backups are encrypted with AES-256-GCM, with a key made from the Recovery Key by PBKDF2-HMAC-SHA256 with 1,200,000 rounds and a random salt. The Recovery Key reaches your other devices through iCloud Keychain, which Apple encrypts end to end, and only an app signed by the same developer can read it there. A new Recovery Key can replace it at any time: the files are sealed again one by one, each as a new file that is read back before it takes the old one's place. A Start Over sets what is in iCloud aside, unopened and unchanged, and begins again with a new key. Changes from several devices are combined with counters, never with clocks. Only a person's deletion erases a picture in iCloud: **Delete for Good** at once, any other deletion once every known device has heard of it and its 30 days are over everywhere.
* **Exported files** are sealed the same way with their own File Password and salt. The file is written to a waiting name, read back and checked before it gets its name. An import checks the whole file before it changes anything.
* **Shares to a person** are sealed for that person's devices only. Each device has two P-256 keys in its Secure Enclave (one to receive, one to sign), made on first use, kept by handle in its own Keychain (never iCloud Keychain), and only their public halves reach People and iCloud. A share holds one random 256-bit content key, sealed for each receiving device with an ephemeral P-256 key agreement and HKDF-SHA256, and AES-256-GCM seals the item and each picture and file as a part of its own under that key, with the header bound to each part. The sending device signs the file. It opens for 24 hours (plus 2 minutes of slack for clocks) and once on all the receiver's devices; the receiving app keeps both limits, not the file, and refuses a file that gives itself a longer time. The sender's own copy of a share or a card file is erased after 5 minutes at the latest; one saved with **Save as File…** on the Mac belongs to the person and is left alone. A person is added only from their card, scanned nearby or checked with 6 words on a call; a share never adds its sender. People live beside the vault in `people.v1`, sealed with the vault's key, never in an export.
* **The clipboard.** A copied value carries the marks that ask clipboard managers not to record it, may reach your nearby devices through Universal Clipboard, and is cleared after 30 seconds on the device that copied it, unless something else was copied since.
* **No network of its own.** TouchSafe opens no connection for your items. iCloud is their only way out, and only when you turn it on. The one exception is the update check of released copies of the Mac app, below, which sends nothing about you or your items. `check.sh network` checks this on every change.
* **Updates of the Mac app.** Released copies update themselves with [Sparkle](https://sparkle-project.org) 2.11.0, the only third-party code in TouchSafe, pinned by its checksum. Both the list of updates and the disk image must carry an Ed25519 signature made with the project's own update key, whose public half is inside the app. The key is not on GitHub. The signature is checked before the disk image is opened. Sparkle can accept a disk image with another key if it has the same Apple Developer ID. TouchSafe turns that off, so neither GitHub nor a stolen Apple certificate is enough to send you an update. The price is that a lost key means one update by hand for everyone. An older version, a list made for another app and an installer package are refused. The updater runs only in the app itself, never in the second run that clears the clipboard. Whoever controls the update key and the release page could still ship a bad update, as with any app that updates itself.
* **The face check is in the app, not in the key.** The key opens for every face or finger set up on the device. TouchSafe remembers which ones it trusts and asks for the Recovery Key when they change. The faces set up before TouchSafe is first used are trusted.
* **What is out of reach of any app.** Software that already runs as you, a screen that someone records with another camera, and anyone who has both your Recovery Key and your iCloud files.

**Three secrets, three names.** Each one opens something different, so none of them is ever asked for in place of another.

| Name | Who makes it | What it opens | Where it is kept |
| --- | --- | --- | --- |
| **Access PIN** | You, 6 digits or more | TouchSafe on this one device, when Face ID or Touch ID cannot | Nowhere. Its key is in this device's Secure Enclave |
| **Recovery Key** | TouchSafe, when you turn on iCloud, and again when you change it or start over | Your items on a new device, and after Face ID or Touch ID was changed | iCloud Keychain, and wherever you wrote it down |
| **File Password** | You, for each exported file | That one file | Nowhere but in your own records |

Signed copies are made by Rapid Crush, Inc. (Apple team J946N9KNJQ): the Mac disk image is signed with its Developer ID, uses the hardened runtime and is notarized, and the iPhone and iPad app goes through TestFlight. TouchSafe has not had an independent security audit. Please [report weaknesses privately](SECURITY.md).

## Known limits

- **No test can prove what only a real device does.** Face ID and Touch ID themselves, the Secure Enclave on an iPhone, the camera, Universal Clipboard, iCloud between real devices, and whether iOS leaves a file behind for some share targets are checked by hand on real devices. The steps are in [TESTING.md](TESTING.md).
- **Universal Clipboard is up to the system.** TouchSafe clears a copy on the device that copied it. How long a nearby device keeps what it received is up to that device.
- **Pictures are in plain view while TouchSafe is unlocked.** A card's picture can show its full number. Only the typed number and codes stay covered until Show.
- **The text of an item has no history.** An edit replaces it. Earlier text is in a daily backup, if one was made that day.
- **A device that stays off holds deleted pictures in iCloud.** Their keys are gone, so nobody can open them, but they take up space until that device is opened or removed in Settings. **Delete for Good** does not wait for it.
- **A device removed in Settings while it is still used** can lose a picture that was deleted elsewhere more than 30 days before and that it never downloaded. Settings asks before it removes a device that was used recently.
- **A removed device that erases itself** can take the only good copy of a picture whose copy in iCloud was damaged without any device having noticed. A damage that a device found and reported keeps the removed device from erasing itself.
- **A restored older vault** does not know what was done on that device after the copy was made. A picture that was put back there in that time can be lost if another device deleted it for good.
- **One device with its clock set a month ahead** empties its own Trash early. Other devices are not affected.
- **A picture that was never sent before its only device was lost is gone.** Turn on iCloud or export a backup.
- **A folder that a Start Over set aside stays in iCloud.** Only **Delete the iCloud Copy** erases it, together with everything else in iCloud.
- **Whoever has your Recovery Key and your iCloud files can open everything.** Keep the key somewhere that has its own lock, not only in a password manager that opens with the same face.
- **The try limit of the Access PIN is kept by the app.** The chip takes each guess only on this device, but it does not count them itself. Software that already runs as you on an unlocked device could try more PINs than TouchSafe allows, so choose more than 6 digits if that worries you.
- **Anything that left TouchSafe,** by sharing, export, Save as a File or a picture that is still in your photo library, is outside its protection.

The design of pictures, sync, deletion and backups, with every rule behind these limits, is in [Design/PHOTOS.md](Design/PHOTOS.md).

## License

[MIT](LICENSE). Copyright (c) 2026 Rapid Crush, Inc. Free to use, change and share, with no warranty.

Released copies of the Mac app include [Sparkle](https://sparkle-project.org) 2.11.0, under the [MIT license](https://github.com/sparkle-project/Sparkle/blob/2.11.0/LICENSE) and those of the parts it contains. The full text is in the app, in `Contents/Resources/Sparkle-LICENSE.txt`.

TouchSafe is an independent project, not affiliated with or endorsed by Apple. Face ID, Touch ID and iCloud are trademarks of Apple Inc. American Express is a trademark of its owner. Every card, name and number in this project and its pictures is invented.

## Contributing

Bug reports, ideas and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), and report security problems [privately](SECURITY.md).
