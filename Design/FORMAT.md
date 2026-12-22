# How TouchSafe stays readable across versions

Status: built on 2026-12-19, in format 1.

A person can have TouchSafe on several devices that are not updated on the same day. A vault written by a newer version must still open on an older one, and nothing in it may get lost there. This page says how, and what a later change has to follow.

## The rule for every later change

- **Add freely.** New kinds of items, new fields, new sides of a photo, new places, new keys in any object of any file: an older version keeps what it does not know and passes it on unchanged.
- **Never take away or change.** A key that an older version reads keeps its name, its type and its meaning. The saved names of kinds, fields and sides never change.
- **Raise `reader` only for a change that an older version cannot keep.** Then that version leaves the file alone and asks for an update.

## The two numbers

Every file that holds items says two numbers at the top of its JSON:

| Number | Means | Today |
|---|---|---|
| `format` | the format of the version that wrote this file | 1 |
| `reader` | the oldest format that can read this file and write it again without losing anything | 1 |

They are in the vault (inside `vault.v1`), in each device file in iCloud, in each daily backup and in the list of an export. A file without them counts as format 1. In the code they are `Format.current` and `Format.reader`, in `Core/Format.swift`.

The header of a file, such as `TouchSafe/device/1` or `TouchSafe/backup/1`, and the `version` of the vault's envelope are about how a file is locked. A change there gets a new header, which older versions already refuse.

## What an older version does

**A file whose `reader` is higher than its own format** is left alone. Nothing in it is written, combined or erased.

- The vault: "Update TouchSafe to open your items. They were saved by a newer version. Nothing was changed." It is not set aside, and no photo is touched.
- The file of another device in iCloud: not combined. Settings says "Another device uses a newer version of TouchSafe." Nothing that waits for the answer of that device is erased.
- An export: refused before anything changes.

**A file that it can read** opens as usual. What it does not know stays where it was. When it writes the file again it writes its own `format`, and keeps the higher `reader` of what it read, so a part that needs a newer reader still says so. Combining takes the higher `reader` of both sides, and an import takes the one of the file.

**An item of a kind it does not know** is listed at the end, in a group of its own called "Needs an Update", as a plain row: its title and "Made by a newer TouchSafe. Update to open it." Nothing else of it is shown. It does not open, and it cannot be edited, chosen about, deleted or deleted for good on this device. It is not offered in the Trash. All of it is kept, sent, combined, exported and imported as it is. If a newer device deletes it, the 30 days of the Trash count here as for every item.

**A field it does not know** of a kind it knows is kept. The form does not show it, and editing the other fields never drops it. Combining counts it as part of the words: two devices that changed it in different ways raise the question as always. On an older device the two versions can then look the same. Whichever the person keeps, the other waits in the Trash for 30 days.

**A picture or file of a kind it does not know** (a photo entry whose `what` is a word other than `file`) is kept with everything in it and passed on unchanged: saved, sent, combined, exported and imported as it is. On the page and in the form it is a plain tile, "Made by a newer TouchSafe", that does not open and is not shared. Nothing here removes it from its item, gives it a side or offers it in the Trash; deleting the whole item takes it along, as every photo. A later kind keeps `key`, `size`, `width` and `height` with their meanings, or its entry is unreadable here and stays as it is. Once its days in the Trash are over, this version drops its key and its `what` but keeps the keys it does not know, so a later kind keeps nothing about its content in keys of its own, or raises `reader`.

**A share to a person** (`TouchSafe/share/1`, see `Core/ShareFile.swift`) carries the same two numbers in its first sealed part. An older version refuses one whose `reader` is higher, whose kind it does not know, or that holds a picture or file of a kind it does not know (a `what` other than `file`), and changes nothing: a share is added whole or not at all. Fields and keys it does not know are kept with the new item. The number after `share/` changes only when an older version could not read the file at all; a card (`TouchSafe/card/1`) follows the same rule.

**Other values it does not know:** a side of a photo shows as Other and stays until the person gives the photo a side. A place that it does not know counts as the list, so nothing is hidden because it is strange.

**Keys it does not know at the top of a file** stay. Those of the vault stay in the vault and are never sent: they may be meant for this device only. Those of this device's own file in iCloud stay in that file when it is written again.

**An item or a photo entry that it cannot read at all** stays in the vault and in iCloud as it is. An export leaves it out and says so, and an import refuses a file that holds one. A later version that would write such an entry raises `reader` instead.

## When to raise `reader`

When older versions would read something wrongly or drop it, for example:

- a key that they read gets another type or another meaning
- marks or the rules of combining change, so that an older device would decide differently about the same files
- a new value of a place that must not count as the list

Set `Format.reader` to the new format and `Format.current` at least as high. Every older version then stops at such a file and asks for an update. Changing to a new way of locking a file is not done with `reader` but with a new header.

## Not covered

- A daily backup or `vault.previous` that a newer version wrote on the same device, read later by an older version on that device. The copy is not read, and nothing is erased while it cannot be read, but the older version can write its own copy of the same day in its place. `vault.previous` counts as unreadable and is replaced as soon as something was deleted for good. This happens only when a device goes back to an older version.
- A mark (its count and device) takes no other keys. Nor do the name of a device in `labels` (its name and count) and a removal in `removed` (its device, `by` and `seen`), see "Devices that are gone" in Design/PHOTOS.md. Both are keys that a version from before them keeps in the vault and does not send; such a version shows the larger name of `names` and, for a removed device, takes a new name as it always did.
- An earlier Recovery Key that this version cannot read is dropped from the vault. It never leaves the device, and this too happens only after going back to an older version.

## What changed with format 1

The files had no numbers before. Now the vault, the device files in iCloud, the daily backups and the list of an export start with `format: 1` and `reader: 1`. The moment a photo came in (`added`) keeps keys that it does not know, as every other object already did. Items of a kind that this version does not know were shown as notes and could be edited. Now they are plain rows that nothing here changes.
