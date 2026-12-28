# Family invite web page

Not online yet: for now people paste the invite link in the app. Findings, free limits and full
steps are in `docs/family-invite-link.md`. After putting it online, build the app with
`--dart-define=INVITE_SITE_LIVE=true`.

What a tapped family invite link opens. Links look like
`https://scenery9.github.io/join/#code=...&v=1&key=...`.

- **The app is installed:** Android opens the link in the app straight away, because
  `.well-known/assetlinks.json` proves the site and the app belong together (Android App Links).
  No other app can take these links.
- **The app does not open it** (e.g. before the site is live): this page shows "Open in FloodReady"
  and "Copy invite".
- Everything after `#` stays on the phone. Browsers never send it to the site, and this page loads
  nothing from anywhere else.

The page in `warning/` does the same for a shared flood warning. The app checks the warning, not the page.

## Put it online (once, free)

1. On GitHub, create a **public** repository named exactly `scenery9.github.io`.
2. Copy everything in this folder into it, including the hidden `.nojekyll` file and the
   `.well-known` folder. Without `.nojekyll`, GitHub Pages skips `.well-known`.
3. In that repository, go to Settings > Pages, pick "Deploy from a branch", choose `main`, then `/ (root)`.
4. Check that https://scenery9.github.io/.well-known/assetlinks.json opens in a browser.
5. Reinstall the app on the phone. Android checks the site again when the app is installed.

## When the signing key changes

`sha256_cert_fingerprints` must match the key the app is signed with. It is the debug key of this
computer for now. To make and add your own key, follow `docs/release-signing-key.md`. To read the debug key:

    keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android

For a Play Store build, add the fingerprint from Play Console > App integrity.

## Using another address

Build with `--dart-define=INVITE_WEB=https://<your-site>/join/`, and change the `android:host` in
`app/android/app/src/main/AndroidManifest.xml` to match.
