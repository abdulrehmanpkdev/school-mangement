# Institution push server (Vercel)

One small serverless function, `api/notify.js`, that sends **free FCM push
notifications** to parents. The Firebase service-account key lives only here
(as an environment variable), never inside the Flutter app.

## 1. Get the Firebase service-account key
Firebase console -> Project settings -> Service accounts -> **Generate new
private key**. A `.json` file downloads. Keep it private (never commit it).

## 2. Convert it to base64
- Windows PowerShell:
  `[Convert]::ToBase64String([IO.File]::ReadAllBytes("service-account.json"))`
- macOS / Linux: `base64 -w 0 service-account.json`

Copy the long text it prints.

## 3. Deploy
```bash
cd push_server
npm install
npx vercel          # first time: log in, accept the defaults
```
In the Vercel dashboard -> your project -> Settings -> Environment Variables,
add:

| Name | Value |
|---|---|
| `FIREBASE_SERVICE_ACCOUNT_B64` | the base64 text from step 2 (Production + Preview) |

Then deploy to production:
```bash
npx vercel --prod
```
You get a URL like `https://institution-push.vercel.app`.

## 4. Connect the app
Open `lib/app/server_config.dart` and set:
```dart
const String kServerBaseUrl = 'https://institution-push.vercel.app';
```
(no trailing slash).

## 5. Test
- Log in as owner/teacher, link a parent (Module 4A login), sign in as that
  parent on an Android phone so the phone registers its push token.
- From the app, send a notification (Module 5/6/7 buttons call this server).
- Or test by hand with curl (use a real Firebase ID token):
```bash
curl -X POST https://YOUR-URL/api/notify \
  -H "Authorization: Bearer <ID_TOKEN>" -H "Content-Type: application/json" \
  -d '{"schoolId":"<schoolId>","type":"announcement","studentIds":["<studentId>"]}'
```

## Notes
- The function checks the caller's Firebase ID token and requires an active
  `owner` or `teacher` of the same institution; anyone else gets 403.
- Max 500 students per call; text is capped (title 60, body 200 characters).
- It writes ONE document to `schools/{id}/notifications_log` per send with
  counts only, never message text.
- Vercel's free "Hobby" plan is meant for non-commercial use. Read Vercel's
  current terms before selling the app; the sender can move to another host
  by changing `kServerBaseUrl` and rewriting this one file.
- Push notifications reach Android/iOS only (Windows has no FCM).
