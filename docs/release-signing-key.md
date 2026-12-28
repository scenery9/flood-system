# How to make the app's signing key

Android checks a signing key before it installs an update, so only the owner of the key can update the
app. Until you make your own key, the release app is signed with the test key of your computer. That
key has a password that everyone knows, so do not share an app signed with it.

You make the key once. Family links, warning links and staff fingerprint sign-in all depend on it.

## 1. Make the key

Open PowerShell and run this command. It asks you to choose a password.

```powershell
keytool -genkeypair -keystore "$HOME\floodready-release.jks" -alias floodready -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=FloodReady"
```

If PowerShell cannot find `keytool`, use its full path, which is in the `bin` folder of your Java
installation.

**Keep two private backups** of `floodready-release.jks` and its password, for example on a USB drive and
in a password manager. If you lose them, you can never update the app on phones that already have it.

## 2. Tell the build where the key is

Create the file `app/android/key.properties` with these four lines. Use `/` in the path, and type the
same password twice. Git ignores this file, so it stays on your computer.

```
storeFile=C:/Users/YOUR-NAME/floodready-release.jks
storePassword=YOUR-PASSWORD
keyAlias=floodready
keyPassword=YOUR-PASSWORD
```

## 3. Add the key's fingerprint to the website file

The fingerprint is a public code that identifies the key, so it is safe to publish.

1. Run this command and copy the long code after `SHA256:`.

   ```powershell
   keytool -list -v -keystore "$HOME\floodready-release.jks" -alias floodready
   ```

2. Open `web_invite/.well-known/assetlinks.json`. Add the code to `sha256_cert_fingerprints`, in quotes
   and with a comma between the two codes. Before you share the app with the public, remove the old
   code, which belongs to the test key.
3. If the website is already online, upload the changed file there too.

## 4. Build and install

1. Build the app.

   ```powershell
   cd app
   flutter build apk --release --dart-define-from-file=secrets.json
   ```

2. Uninstall the old app from each test phone, then install the new one. Android refuses to update an
   app when the key is different, so this is needed once.

Uninstalling removes what was saved on the phone, so join the family again with the invite link and
type the household details again.
