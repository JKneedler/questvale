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
