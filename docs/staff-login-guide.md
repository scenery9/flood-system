# How to create a staff login

Staff need a login to change relief centres in the live app. You create it once for each person in
Supabase. There is no sign-up page in the app, so the public cannot make a staff account.

It has two parts. Part 1 creates the login, and Part 2 says what that person is allowed to do. The
app refuses a login that has only Part 1.

## Before you start

- You can open the project at https://supabase.com/dashboard.
- All the SQL files in the [README](../README.md#step-2-create-the-tables) have been run, and
  `supabase/staff_changes.sql` was the last one.
- The app was built in live mode (with `app/secrets.json`). In sample mode there is no sign-in.

## Choose a role

| Role | What they can manage | What you must give them |
|---|---|---|
| Super Admin | Every relief centre and store | Nothing extra |
| Coordinator | One district | The district name |
| Field Officer | One store and the centres it supplies. They cannot add centres, or change capacity or map pins. | The store name |

Create a **Super Admin** first.

## Part 1. Create the login

1. Go to https://supabase.com/dashboard and click your project.
2. In the left menu, click **Authentication**, then **Users**.
3. Click **Add user**, then **Create new user**.
4. In **Email**, type the username followed by `@staff.floodready.invalid`.
   - Example: `admin1@staff.floodready.invalid`
   - The username must have 3 to 30 characters. Use only small letters, numbers, dots or underscores.
   - Keep the part after `@` exactly as shown, because the app adds it at sign-in. It is not a real
     email address, so no email is ever sent to it.
5. In **Password**, type a password with at least 8 characters. Include a capital letter, a small
   letter, a number and a symbol such as `@` or `#`.
6. Tick **Auto Confirm User**. Without it, the person cannot sign in.
7. Click **Create user**. The new email now appears in the list.

## Part 2. Give the login a role

1. In the left menu, click **SQL Editor**, then open a new query.
2. Copy **one** of the blocks below and paste it in.
3. Change the full name, the username and the email to match Part 1.
4. Click **Run**.

**Super Admin**

```sql
insert into public.staff_profiles (id, full_name, username, role)
select id, 'Main Admin', 'admin1', 'super_admin'
from auth.users
where email = 'admin1@staff.floodready.invalid'
returning username, role;
```

**Coordinator** (change `KLANG` to their district)

```sql
insert into public.staff_profiles (id, full_name, username, role, assigned_district)
select id, 'Klang Coordinator', 'klang1', 'coordinator', 'KLANG'
from auth.users
where email = 'klang1@staff.floodready.invalid'
returning username, role, assigned_district;
```

Type the district in capital letters.

- Selangor: `GOMBAK`, `HULU LANGAT`, `HULU SELANGOR`, `KLANG`, `KUALA LANGAT`, `KUALA SELANGOR`,
  `PETALING`, `SABAK BERNAM`, `SEPANG`
- Melaka: `ALOR GAJAH`, `JASIN`, `MELAKA TENGAH`

**Field Officer** (change `DEMO Klang Depot` to their store)

```sql
insert into public.staff_profiles (id, full_name, username, role, assigned_resource_point_id)
select u.id, 'Klang Officer', 'officer1', 'field_officer', r.id
from auth.users u, public.resource_points r
where u.email = 'officer1@staff.floodready.invalid' and r.name = 'DEMO Klang Depot'
returning username, role;
```

To see the store names, run `select name, district from public.resource_points;`.

**Check the result.** You should see one row with the username and role. If you see no rows, the email,
or the store name for a Field Officer, does not match. Correct it and run the block again.

## Part 3. Sign in on the phone

1. Open FloodReady and tap **More** at the bottom.
2. Tap **Relief centre staff** 5 times quickly. The *Staff sign-in* page opens.
3. In **Username**, type only the username, such as `admin1`. Do not type the `@` part.
4. Type the password and tap **Sign in**.

Closing the app signs the person out, so they sign in again next time. The staff pages also lock after 15
minutes without use, and open again with the phone's fingerprint or PIN.

## Sign in with a fingerprint (optional)

This uses a passkey, which is a sign-in key that stays on the person's phone, so there is no password to
steal. Supabase still calls passkeys experimental, so the password keeps working as a backup.

Set it up once.

1. Put the website online and build the app with `INVITE_SITE_LIVE=true`. The steps are in
   [family-invite-link.md](family-invite-link.md).
2. Turn the app's signing fingerprint into the form that Supabase needs. Paste the code after `SHA256:`
   from [release-signing-key.md](release-signing-key.md) into the first line, then run both lines in
   PowerShell.

   ```powershell
   $code = "PASTE-THE-CODE-HERE"
   "android:apk-key-hash:" + [Convert]::ToBase64String([byte[]]($code -split ":" | ForEach-Object { [Convert]::ToByte($_, 16) })).TrimEnd("=").Replace("+", "-").Replace("/", "_")
   ```

3. In Supabase, open **Authentication > Passkeys** and turn passkeys on. For the relying party ID, which
   is the website name, type `scenery9.github.io`. For the origin, paste the line from step 2.

Each staff member then signs in once with the password and taps **Use fingerprint next time**.

## See who changed what

Open **Table Editor > staff_changes** in Supabase. Each row shows the time, the username, and the value
before and after the change. Nobody can edit these rows in the app. Changes to staff accounts made in
Supabase show the username `dashboard`.

## Part 4. Check that changes reach other phones

You need two phones with the live app and internet.

1. On both phones, open the same relief centre.
2. On the staff phone, change the people count of that centre.
3. Watch the other phone. The number should change within a few seconds without a refresh.
4. Tap **Undo** on the staff phone, because this changes your real data.

## If something goes wrong

| What you see | What to do |
|---|---|
| Wrong username or password, or this account is switched off | Check that you typed only the username. Then check that Part 2 gave one row. |
| Sign-in fails with the right password | In **Authentication > Users**, open the user and check that the email is confirmed. If it is not, delete the user and repeat Part 1 with **Auto Confirm User** ticked. |
| Could not sign in. Check your internet and try again. | Check the phone's internet connection, then try again. |
| Too many tries | Wait a few minutes, then try again. |
| The staff page opens without asking for a login | The app is in sample mode. Build it again with `--dart-define-from-file=secrets.json`. |
| `duplicate key` error in Part 2 | This person already has a role, or someone else has that username. |
| `violates foreign key constraint` error in Part 2 | The district name is wrong. Copy it from the list above. |
| There is no fingerprint button | The person must sign in with the password once and tap **Use fingerprint next time**. The app must also be built with `INVITE_SITE_LIVE=true`. |
| The other phone does not change | Check that `supabase/live_updates.sql` was run, and that both phones have the new app. The other phone still updates within 15 minutes. |

## Switch off a login

Open **SQL Editor**, change the username and click **Run**.

```sql
update public.staff_profiles set active = false
where username = 'klang1'
returning username, active;
```

If a staff phone is lost, switch off its login straight away.

Use `true` instead of `false` to switch it on again. The database refuses to switch off the last
Super Admin.

If someone forgets their password, switch off the old login and create a new one with a different
username. The app cannot send a reset email, because the staff email addresses are not real.
