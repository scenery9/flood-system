# Security steps left for FYP2

Last updated 29 December 2026.

The code for everything here is already written and tested on the computer. What is left is setting it up,
so there is no new programming in Parts 1 to 3. Do the parts in this order, because each one depends on
the part before it.

| Part | What it turns on | Status |
|---|---|---|
| Before you start | Phone checks for the security work already in use | Not done yet |
| 1. Signing key | A private key that only you can use to update the app | Not done yet |
| 2. Website | Tap-to-join family links, family QR code and offline QR warnings | Not done yet |
| 3. Staff fingerprint sign-in | Staff sign in with one touch instead of a password | Not done yet |

**Already done.** All database files, including `security_2.sql` and `staff_changes.sql`, were run in
Supabase on 29 December 2026. Do not run them again.

**Until then, the app works as normal.** Family members join by pasting the invite link in the app, and
staff sign in with their password. The app uses the test key of this computer, so follow these three rules.

- Build the app only on this computer, because another computer has a different test key.
- Keep a private backup of `C:\Users\ASUS\.android\debug.keystore`.
- Share the app only with testers, not with the public.

---

## Before you start. Phone checks

Build the app in the `app` folder.

```powershell
flutter build apk --release --dart-define-from-file=secrets.json
```

Install `app\build\app\outputs\flutter-apk\app-release.apk` over the old app **without uninstalling it**,
then do these checks. Checks 3 and 5 need a second phone.

| No. | What to do | What should happen |
|---|---|---|
| 1 | Open the updated app. | The family, household details and emergency contact are still there. |
| 2 | Open a relief centre and send "We're coming". Mark it as **Left** afterwards, because this is the real database. | It is sent after a short wait. Note the seconds on your slowest phone. |
| 3 | Invite the second phone and let it join. Remove that person, then paste the old link on the second phone. | The old link is refused, and a new link works. |
| 4 | Sign in as staff and leave the staff page open for 15 minutes without touching it. | A lock page appears, and the fingerprint or PIN opens it. |
| 5 | On the **second phone only**, go to **More > Delete my data** and confirm. This cannot be undone. | That phone's app is like new, and the family is still on the main phone. |

These are checks M-SEC1 to M-SEC4 and M-SEC8 in [ui_test_plan.md](ui_test_plan.md).

---

## Part 1. Signing key

Android uses this key to confirm that an update really comes from you. Do it before you have many real
users, because every phone must reinstall the app once when the key changes.

### 1.1 Make the key

1. Open PowerShell and run this command. It asks you to choose a password.

   ```powershell
   keytool -genkeypair -keystore "$HOME\floodready-release.jks" -alias floodready -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=FloodReady"
   ```

   If PowerShell cannot find `keytool`, replace it with `& "D:\Java\bin\keytool.exe"`.

2. Keep two private backups of `floodready-release.jks` and its password. If you lose them, you can never
   update the app on phones that already have it.

### 1.2 Tell the build where the key is

Create the file `app/android/key.properties` with these four lines. Type the same password twice, and use
`/` in the path. Git ignores this file, so never add it by force.

```
storeFile=C:/Users/ASUS/floodready-release.jks
storePassword=YOUR-PASSWORD
keyAlias=floodready
keyPassword=YOUR-PASSWORD
```

### 1.3 Add the fingerprint to the website file

The fingerprint is a public code that identifies the key, so it is safe to publish.

1. Run this command and copy the long code after `SHA256:`. Keep it nearby, because Part 3 needs it too.

   ```powershell
   keytool -list -v -keystore "$HOME\floodready-release.jks" -alias floodready
   ```

2. Open `web_invite/.well-known/assetlinks.json` and add the code to the list, so that it looks like this.

   ```json
   "sha256_cert_fingerprints": [
     "7F:59:A1:33:99:65:6E:A4:67:34:CB:04:79:6F:96:C3:1F:E2:B2:93:4D:54:A1:4B:5D:A5:64:4F:89:4B:C1:1D",
     "PASTE-YOUR-NEW-CODE-HERE"
   ]
   ```

   The first code belongs to the test key. Keep it while you are testing, and remove it before you share
   the app with the public.

### 1.4 Build and reinstall

1. Build the app again with the command in *Before you start*.
2. Uninstall the old app from each test phone, then install the new one.
3. Join the family again with the invite link and type the household details again, because uninstalling
   removes them.

**Check.** Run this command in the `app\android` folder. Under `Variant: release`, the store should be
`floodready-release.jks` and not `debug.keystore`.

```powershell
.\gradlew.bat -q :app:signingReport
```

---

## Part 2. Website

The website is four small files on GitHub Pages, which is free. It proves to Android that the links belong
to your app. The free limits are explained in [family-invite-link.md](family-invite-link.md).

### 2.1 Create the website

1. On github.com, sign in as `scenery9` and go to **+ > New repository**.
2. Name it exactly `scenery9.github.io`, choose **Public**, tick **Add a README file** and click
   **Create repository**. This is separate from the project, so none of the project code becomes public.
3. Use **Add file > Create new file** four times, and click **Commit changes** after each one. Typing `/`
   in the name makes a folder.

   | File name on GitHub | What to paste |
   |---|---|
   | `.well-known/assetlinks.json` | Everything in `web_invite/.well-known/assetlinks.json` |
   | `join/index.html` | Everything in `web_invite/join/index.html` |
   | `warning/index.html` | Everything in `web_invite/warning/index.html` |
   | `.nojekyll` | Nothing. Leave it empty. Without it, GitHub hides the `.well-known` folder. |

4. Go to **Settings > Pages**. Under **Source**, choose **Deploy from a branch**, then `main` and
   `/ (root)`, and click **Save**. Wait one or two minutes.

### 2.2 Check the website

| Open this address | What you should see |
|---|---|
| https://scenery9.github.io/.well-known/assetlinks.json | The file with your key codes |
| https://scenery9.github.io/join/ | "This invite link is broken", which is correct when there is no invite |
| https://scenery9.github.io/warning/ | The warning page, not a 404 page |

### 2.3 Switch it on in the app

1. Push the project to GitHub if you have not done so, because the forecast job there must run the new code
   that signs each warning.
2. Build the app with the extra switch at the end. From now on, use this command for every build.

   ```powershell
   flutter build apk --release --dart-define-from-file=secrets.json --dart-define=INVITE_SITE_LIVE=true
   ```

3. Uninstall the app and install the new one, because Android checks the website when the app is installed.
   To avoid reinstalling twice, you can finish Parts 1 and 2 before you reinstall.

### 2.4 Check it on phones

| What to do | What should happen |
|---|---|
| Send a family invite by WhatsApp and tap it on a second phone. | The app opens on *Join a family*, with no browser. |
| Scan the family QR code with the phone camera. | The same page opens. |
| Open a station at Alert or above and tap the share icon. Put a second phone in airplane mode and scan the QR code. | The app opens and shows the warning as real, with its level. |
| Scan the same QR code more than 3 hours after the river reading. | The app says that the warning is out of date. |

The warning QR code only appears when a station is at Alert or above, so this check may have to wait for a
rainy day.

---

## Part 3. Staff fingerprint sign-in

This uses a passkey, which is a sign-in key that stays with the staff member, so there is no password to
steal. Supabase called this feature experimental in December 2026, so check its
[passkey page](https://supabase.com/docs/guides/auth/passkeys) for changes first. The password keeps working
as a backup.

### 3.1 Turn the key code into the form that Supabase needs

Paste the code from step 1.3 into the first line, then run both lines in PowerShell. Copy the result, which
starts with `android:apk-key-hash:`.

```powershell
$code = "PASTE-THE-CODE-HERE"
"android:apk-key-hash:" + [Convert]::ToBase64String([byte[]]($code -split ":" | ForEach-Object { [Convert]::ToByte($_, 16) })).TrimEnd("=").Replace("+", "-").Replace("/", "_")
```

### 3.2 Turn on passkeys in Supabase

Open **Authentication > Passkeys** in the Supabase dashboard, turn on **Enable Passkey authentication**, fill
in these fields and save.

| Field | What to type |
|---|---|
| Relying Party Display Name | `FloodReady` |
| Relying Party ID | `scenery9.github.io` |
| Relying Party Origins | The result from step 3.1 |

If you also want to test with apps signed with the test key, add a comma and this second value. Remove it
before you share the app with the public.

```
android:apk-key-hash:f1mhM5llbqRnNMsEeW-Wwx_ispNNVKFLXaVkT4lLwR0
```

Do not change the Relying Party ID later, because every saved fingerprint sign-in would stop working.

### 3.3 Set it up for each staff member

1. Sign in once with the username and password.
2. Tap **Use fingerprint next time** and follow the phone's prompt.

**Check.** Close the app, open *Staff sign-in* again and use the fingerprint button. One touch should sign
the person in. If a staff phone is lost, switch off that login straight away with the steps in
[staff-login-guide.md](staff-login-guide.md).

---

## Other ideas for FYP2

These three ideas have no code yet, so they need a plan first.

- **Public proof of each forecast.** GitHub records which code made each forecast file, so anyone can check
  it. It uses [actions/attest](https://github.com/actions/attest) and is a small job.
- **Family keys that change by themselves.** The family gets a new secret key whenever someone leaves. It uses
  the MLS standard through [openmls](https://github.com/openmls/openmls). This is a large job, and it suits
  the location sharing work.
- **"See live river level" button on the Shared warning page.** It opens the live station page
  (`StationDetailScreen` with the card's `stationId`). It mainly helps relatives who are away and do not
  follow that station. This is a small job, and it is useful only after the website is online.

## Reminders

- Three private notes stop being tracked by Git with the next commit. Several README links to them will then
  stop working on GitHub, so remove those links or choose to share the notes.
- A native speaker should check the new Malay and Chinese text.
- `ml/osv-scanner.toml` holds two exceptions for LightGBM and Pillow that expire on 31 March 2027. Check by
  then whether a fixed version is available.
