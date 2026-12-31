# Firebase (cloud backup and sign-in)

Design: vault `05_Development/Architecture/Cloud Sync.md` (QUES-46).

- **Config is never committed** (this repo is public). Put the iOS config at
  `ios/Runner/GoogleService-Info.plist` (gitignored). The Xcode build phase
  "Firebase Config" copies it into the app and adds the Google sign-in URL
  schemes. Without it the app builds and runs device-only, with sign-in hidden.
- **Security rules** live here and are pasted into the Firebase console
  (Firestore → Rules, Storage → Rules): `firestore.rules`, `storage.rules`.
- **Layout:**
  - Firestore `users/{uid}/characters/{characterId}`: name, class, level,
    dbVersion, hash, uploadedAt, holderDeviceId, unsavedSince, slot.
  - Storage `users/{uid}/characters/{characterId}/{a|b}.json.gz`: the latest
    snapshot and the one before it.

## Testing against the local emulators (no real account)

1. `cd firebase && firebase emulators:start --project questvale --only auth,firestore,storage`
   (UI at http://127.0.0.1:4000; data is thrown away when it stops).
2. Build a debug app with `--dart-define=QV_FIREBASE_EMULATOR=true`, e.g.
   `flutter build ios --simulator --debug --dart-define=QV_FIREBASE_EMULATOR=true`.
3. In that build, **Sign in with Google** signs in a fake "Dev Player" account
   in the Auth emulator; nothing reaches the real project. Release builds
   ignore the flag.

## Deploying the rules

`cd firebase && firebase deploy --only firestore:rules,storage --project questvale`
