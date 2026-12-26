# Installing the unsigned IPA on an iPhone

This fork ships an unsigned `.ipa` built by `.github/workflows/ios-unsigned-ipa.yml`.
There is no App Store build and no Apple Developer account behind it: the IPA has
no signature, so an iPhone will not install it until you sign it yourself with
your own Apple ID. That is what the steps below do.

## Requirements

- iPhone on **iOS 26.0 or later** (the app's deployment target is 26.0).
- A Windows PC with a USB cable.
- [Sideloadly](https://sideloadly.io) (free) and Apple's USB driver — either the
  **Apple Devices** app from the Microsoft Store or iTunes.
- Any Apple ID, including a free one. A paid developer account is not needed.

## 1. Get the IPA

Two ways, same file:

- Download the `BetterNiim-unsigned-ipa` artifact from the latest successful
  **Unsigned IPA** run on the repository's Actions page
  (`Actions → Unsigned IPA → latest green run → Artifacts`). GitHub requires
  you to be signed in to download artifacts, and artifacts expire after a
  while.
- Or trigger a fresh build yourself: push to `main`, or run the workflow by hand
  from the Actions tab, then download the artifact.

Unzip the artifact — it contains `BetterNiim-unsigned.ipa`.

## 2. Prepare the iPhone

1. Connect the iPhone to the PC with a USB cable and tap **Trust**.
2. On the iPhone open **Settings → Privacy & Security → Developer Mode**, turn it
   on, and restart when asked. (The switch only appears once the phone knows a
   development-signed app is involved or, on some iOS versions, after the first
   install attempt.)

## 3. Sign and install with Sideloadly

1. Open Sideloadly and drag `BetterNiim-unsigned.ipa` into the IPA field.
2. Enter your Apple ID. Leave the bundle ID as is (`place.slop.betterniim`).
3. Click **Start** and enter your Apple ID password when prompted. The password
   goes to Apple to request a signing certificate; Sideloadly does not keep it.
4. Wait for Sideloadly to finish and report success.

## 4. Trust the app on the iPhone

1. **Settings → General → VPN & Device Management** → tap your Apple ID under
   Developer App → **Trust**.
2. Open BetterNiim. Allow Bluetooth access when asked — the app talks to
   NIIMBOT printers over BLE.

## 5. Using the JCYDY template importer

1. Open the **My labels** library screen.
2. Tap the toolbar button **Import JCYDY template** (the download-arrow icon).
3. Pick a JCYDY (精臣云打印) template JSON file. It becomes a saved label you can
   open in the editor and print.

What the importer maps, and what it skips:

- `text` → text element; `barcode` → barcode; `qrcode` / `qr_code` / `qr` → QR code.
- Other element types (image, table, shape, line, date, serial) are skipped for now.
- `codeType` 24 is treated as EAN-13 when the value is 12 or 13 digits; every other
  barcode code type falls back to Code 128.
- A text element with a non-empty `fieldName` becomes the placeholder
  `{{fieldName|sample}}`, where `sample` is the template's `value`: with no data
  rows it prints the sample text, and once you supply the field it prints your data.
- A text element without a usable `fontSize` leaves the size automatic (fit to frame).
- `paperType` is read as a NIIMBOT label type byte. This mapping has not been
  checked against a physical JCYDY template print; treat it as a guess.

## Limits of a free Apple ID

- Apps signed with a free Apple ID **expire after 7 days**. To keep using the
  app, connect the phone to the PC and sideload the same IPA again.
  Sideloadly can also refresh automatically while the phone is connected.
- A free Apple ID can hold at most **3 sideloaded apps** at a time and register
  **10 App IDs per week**.
- An unsigned IPA cannot be installed through AirDrop or the Files app; it must
  be signed by a tool such as Sideloadly (or AltStore / SideStore).
- Installing a newer build with the **same Apple ID and bundle ID** overwrites
  the old one.

## If something goes wrong

- **Build failed on GitHub**: open the run, check the failed step. The usual
  causes are the Xcode version selected on the runner or a compile error.
- **Install rejected on the phone**: confirm iOS is 26.0 or later, Developer
  Mode is on, and the USB cable is a data cable.
- **App stops opening after a week**: the signature expired — sideload again.
