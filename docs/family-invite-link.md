# Family invite link: what works now, and how to make it tappable

Status (7 Dec 2026): **paste the link in the app.** Tap-to-join and the QR code are built and tested,
but switched off until the invite web page is online.

## How joining works now (no website needed)

1. The admin opens Family > *Quick invite*, then sends the message by WhatsApp, SMS or Copy. The message
   says: copy the link, open FloodReady > Centres > Family > *Join with an invite link*, and paste it.
2. The app checks the link on the phone first. A wrong link shows "Not a FloodReady family invite"
   under the field, and nothing is sent.
3. The *Join a family* screen shows the family name and how many people are on the list. Only the
   invite code goes to the server.
4. *Who are you?* offers someone already on the list without the app ("I am Ah Ma") or someone new.
   The family key from the link is then saved on the phone.

The link is `https://scenery9.github.io/join/#code=...&v=...&key=...`. Pasting it works whether or not
that site exists. The app also accepts the older `floodready://family/join?...#key=...` form.

## Why tapping and the QR code need a website

| | Paste in app | Tap in WhatsApp/SMS | Scan QR with camera |
|---|---|---|---|
| Works now | Yes | No: opens a GitHub "404" page | No: same 404 |
| After the site is live | Yes | Yes: opens the app on *Join a family* | Yes |

- Chat apps only make `https://` links tappable. A `floodready://` link shows as plain text.
- Android opens an `https://` link in an app only after it checks the website: the file
  `https://scenery9.github.io/.well-known/assetlinks.json` must list the app's package and signing
  fingerprint. This is Android App Links. Once checked, no other app can take these links. Any app can
  claim a custom scheme like `floodready://` (Liu et al., 2017, below).
- So for tap and scan, the files in `web_invite/` must be online.

## Findings on free hosting (GitHub Pages)

From GitHub's own docs (checked 7 Dec 2026):

| Item | Free limit | This page uses |
|---|---|---|
| Site size | 1 GB | about 7 KB (4 small files) |
| Traffic | 100 GB a month, a "soft" limit | about 5 KB per opened invite, so about 20 million opens a month |
| Updates | 10 an hour, a soft limit | only when the files change |

- **Free** on a free GitHub account when the repository is **public**. Pages on a private repository
  needs a paid plan. The page holds no secrets, because keys travel only in the links.
- **No surprise bills.** Going over a soft limit does not cost money: GitHub may stop serving the site
  or send an email. GitHub can only charge an account that has a payment method, so do not add one.
  Settings > Billing and licensing should show $0.
- **Allowed use:** Pages may not run a business or sell things; a student project is fine.
- **No domain to buy:** `scenery9.github.io` comes with the account.

Sources:
- GitHub Pages limits: https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits
- About GitHub Pages: https://docs.github.com/en/pages/getting-started-with-github-pages/about-github-pages
- Product usage included with each plan: https://docs.github.com/en/billing/reference/product-usage-included

## Findings on debug builds (no Play Store yet)

- The fingerprint in `web_invite/.well-known/assetlinks.json` is this computer's debug key:
  `7F:59:A1:33:...:C1:1D`. Debug builds are signed with it, and so are release builds until you make
  your own key ([release-signing-key.md](release-signing-key.md)).
- **Only builds made on this computer** will open tapped links directly. Every computer has its own
  debug key. For a teammate's laptop, add their fingerprint as a second line in
  `sha256_cert_fingerprints`. To read it:
  `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android`
- Android checks the site **when the app is installed**, so reinstall after the site goes live.
- If the check fails, the invite page still offers *Open in FloodReady* (hands the invite to the app on
  the phone) and *Copy invite* (then paste).
- For the Play Store later: add the fingerprint shown in Play Console > App integrity. Nothing else
  changes.

## Steps to switch on tap-to-join and the QR code

1. On github.com, signed in as scenery9, go to **+ > New repository**. Name it exactly
   `scenery9.github.io`, choose **Public**, tick *Add a README file*, and click **Create repository**.
2. Use **Add file > Create new file** four times. Typing `/` in the name makes a folder.
   - `.well-known/assetlinks.json`: paste the contents of `web_invite/.well-known/assetlinks.json`.
   - `join/index.html`: paste the contents of `web_invite/join/index.html`.
   - `warning/index.html`: paste the contents of `web_invite/warning/index.html`. It opens shared flood
     warnings.
   - `.nojekyll`: leave it empty. Without it, GitHub Pages skips the `.well-known` folder.

   Click **Commit changes** after each one.
3. Go to **Settings > Pages > Source: Deploy from a branch**, choose `main` and `/ (root)`, then click
   **Save**. Wait 1-2 minutes.
4. Check the site:
   - https://scenery9.github.io/.well-known/assetlinks.json shows the file;
   - https://scenery9.github.io/warning/ opens;
   - https://scenery9.github.io/join/ says "This invite link is broken" (correct with no invite);
   - Google's checker lists `com.scenery9.floodready`:
     https://digitalassetlinks.googleapis.com/v1/statements:list?source.web.site=https://scenery9.github.io&relation=delegate_permission/common.handle_all_urls
5. Build with the switch on: `flutter run --dart-define-from-file=secrets.json --dart-define=INVITE_SITE_LIVE=true`.
   Uninstall the old app first, so Android checks the site.
6. Optional, with the phone plugged in: `adb shell pm get-app-links com.scenery9.floodready` should
   say `scenery9.github.io: verified`.
7. Run the manual checks M-INV1 to M-INV3 in `ui_test_plan.md`.

Creating this repository does not push any project code: it is a separate repository.

## Research note

- Liu, F., Wang, C., Pico, A., Yao, D., & Wang, G. (2017). Measuring the insecurity of mobile deep links
  of Android. In *26th USENIX Security Symposium* (pp. 953-969). USENIX Association.
  https://www.usenix.org/conference/usenixsecurity17/technical-sessions/presentation/liu (no DOI;
  USENIX does not issue them)
  - Foundational. Scheme links can be hijacked by other apps, and few apps set up verified App Links
    correctly.
  - No 2023-2026 study on this was found. Marked "Check needed" in `references.md` (ref 37).
