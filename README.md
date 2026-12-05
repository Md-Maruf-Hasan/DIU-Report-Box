# DIU Report Box

DIU Report Box is a mobile application for university students at Daffodil International University (DIU).

## Key Features

1. **Authentication**:
   - University email (`@diu.edu.bd`) restriction on client & Cloud Functions.
   - Email verification enforcement gate.
2. **Lost & Found**:
   - Feed with category and status filter (All / Lost / Found / Resolved).
   - Up to 3 photos, location, contact method, resolve/delete actions.
3. **General Q&A / Discussion**:
   - Post with profile or anonymously.
   - Anonymous author identity is protected server-side in an admin-only collection.
   - Comments with anonymous toggle, like count, sorting.
4. **Specific Report (Maintenance Routing)**:
   - Direct student reports for campus facilities (Electrical, IT, Furniture, Plumbing, AC/Light, etc.).
   - Automatic SMS dispatch to designated department maintenance staff using SMS gateways.
   - English GSM <= 160 char formatting with human-readable reference numbers (e.g., `R-1042`).
   - Anti-spam rate limiting (5 reports per 24 hours per student, enforced server-side).
   - Real-time status tracking (`submitted -> sms_sent -> resolved`).
5. **Resource Materials**:
   - 3 sub-sections: Previous Questions (Image/PDF), Notes (Image/PDF/Link), Others (Image/PDF/Link).
   - Attachment validation (PDF <= 10MB, Image <= 5MB).
   - Department, course code, and semester filtering.
6. **Admin Moderation & Management**:
   - Review reported content.
   - Manage department rooms and maintenance contacts.
   - Monitor failed SMS delivery and manually trigger retries.

---

## Tech Stack

- **Framework**: Flutter (Dart null-safety)
- **State Management**: Riverpod (`flutter_riverpod`)
- **Routing**: `go_router`
- **Authentication**: Firebase Authentication (Email/Password)
- **Backend**: Supabase PostgreSQL, Realtime, Storage, and Edge Functions
- **SMS Gateway**: SSL Wireless / BulkSMSBD / Alpha SMS / Sandbox Mock
- **Push Notifications**: Disabled on Android; Firebase is restricted to Authentication.

---

## Setup & Local Development

### 1. Prerequisites
- **Flutter SDK**: Installed and added to PATH (`C:\flutter\src\flutter\bin`)
- **Node.js**: v20+ with npm
- **Firebase CLI**: `npm install -g firebase-tools`
- **Java**: JDK 17+ (for Firebase Emulators)

### 2. Configure Firebase Authentication
1. Create a Firebase project in the Firebase Console.
2. Enable **Authentication** (Email/Password).
4. Run FlutterFire CLI:
   ```bash
   flutterfire configure --project=<your-firebase-project-id>
   ```

### 3. Configure Supabase
1. Create a Supabase project.
2. In **Authentication → Sign In / Providers → Third-Party Auth**, add the Firebase project ID. The Firebase ID token's `sub` is used as the Supabase user/profile ID.
3. Keep the Firebase Auth custom-claims handler deployed. New and existing users need the Firebase custom claim `role: authenticated`; the existing `functions/scripts/migrate_supabase_auth_claims.js` script updates existing accounts. Users must sign out and back in after claim migration.
4. Run `supabase/schema.sql` in the Supabase SQL Editor. This creates the tables, relationships, indexes, role-based RLS policies, RPCs, and Realtime publication membership. It does not delete or migrate Firebase/Firestore records.
5. In **Storage**, create a **private** bucket named `app-files`, with a 10 MiB size limit and allowed MIME types `image/jpeg`, `image/png`, `image/webp`, and `application/pdf`. Then run `supabase/storage_policies.sql` in the SQL Editor. Do not make this bucket public.
6. Configure the Edge Function secrets in Supabase. Keep all service-role and SMS provider secrets server-side:
   - `SUPABASE_WEBHOOK_SECRET`
   - `SMS_GATEWAY_PROVIDER` (`ssl_wireless`, `bulksmsbd`, or `alpha_sms`)
   - `SMS_API_KEY` and the selected provider's `SMS_SID`, `SMS_DOMAIN`, or `SMS_SENDER_ID` as applicable
7. Deploy `retry-failed-sms` and `report-created` from `supabase/functions/`. In **Database → Webhooks**, configure a `reports` **INSERT** webhook to `https://<project-ref>.supabase.co/functions/v1/report-created` with the header `x-webhook-secret: <SUPABASE_WEBHOOK_SECRET>`. Do not put a service-role key in the webhook or Flutter app.
8. Promote the initial administrator from the Supabase SQL Editor after that user's profile exists:
   ```sql
   update public.users set role = 'admin' where id = '<firebase-uid>';
   ```
   Use `role = 'teacher'` for teacher accounts. Never grant roles through client-side profile writes.
9. Run the app with the Supabase project URL and publishable (anon) key:
   ```bash
   flutter run --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon-key>
   ```
   The Firebase ID token is supplied to Supabase by the app. Never put a Supabase `service_role` key in Flutter, a web bundle, or source control.
10. Files are stored in the private bucket. Lost & Found, report, and resource files are under the caller's Firebase UID folder; anonymous Q&A images use random `qa/{uploadId}` paths. The app creates short-lived signed URLs for viewing.

Existing Firestore records are left untouched. Export and import the existing departments, rooms, profiles, and content into the matching Supabase tables before switching a live demo; do not delete the old Firestore data or disable the legacy Firebase Functions until the Supabase flows have been verified.

Android push notifications are intentionally disabled to honor the Firebase-Authentication-only requirement. OneSignal Android delivery requires FCM credentials, which were explicitly declined.

### 4. Running Firebase Local Emulators
To test Firebase Authentication and the legacy migration/rollback Functions:
```bash
firebase emulators:start
```
The emulator UI will be available at `http://localhost:4000`.

### 5. Install Legacy Firebase Auth Functions Dependencies & Build
```bash
cd functions
npm install
npm run build
```
Keep the Firebase Auth custom-claims handler deployed so Firebase ID tokens can authenticate with Supabase:
```bash
npm run deploy
```
For existing accounts, migrate their Firebase claims once:
```bash
node scripts/migrate_supabase_auth_claims.js
```
Firebase's application role (`student` or `admin`) is stored separately in the `appRole` claim.
After migration, users should sign out and sign back in to refresh their Firebase ID tokens.

### 6. Run Legacy Firebase Security Rules Unit Tests
```bash
cd functions
npm test
```

### 7. Run the Flutter App
```bash
flutter pub get
flutter run
```

To preview the main UI without connecting Firebase, run:
```bash
flutter run -d chrome --dart-define=DEMO_PREVIEW=true
```
This mode uses sample data, skips Firebase initialization, and disables backend actions.

---

## Project Structure
```
lib/
  main.dart
  app/            # App routes, theme, constants
  core/           # Utilities, validators, shared widgets, error handling
  features/
    auth/         # Sign up, domain verification, login, password reset
    home/         # Navigation shell & 4 tabs
    lost_found/   # Feed, creation, resolution, filtering
    qa/           # Posts, comments, likes, anonymous posting
    reports/      # Submit maintenance report & My Reports tracker
    resources/    # Previous questions, notes, and attachments
    profile/      # User settings & my posts
    admin/        # Moderation, maintenance contacts, SMS retry
functions/        # TypeScript Cloud Functions
supabase/         # PostgreSQL schema, RLS, Storage policies, Edge Functions
firestore.rules   # Security rules
DECISIONS.md      # Architecture log
```
