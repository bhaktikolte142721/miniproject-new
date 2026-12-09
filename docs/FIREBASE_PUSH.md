# Android critical alert notifications

SENTINEL-Ward sends a high-priority FCM notification for each new critical alert. The Android notification channel plays the bundled alarm sound when the app is in the background. The existing live alarm handles foreground alerts.

## Configure deployment

1. Register Android package `com.sentinelward.sentinel_ward_mobile` in your Firebase project and save its Android configuration at `mobile/android/app/google-services.json`.
2. Enable Firebase Cloud Messaging API in the same project. Configure Railway's backend service with `FIREBASE_SERVICE_ACCOUNT_JSON` containing the service account JSON authorized to send FCM messages. Keep the service account credential in Railway variables.
3. Deploy the backend, build and install the signed Android APK, then sign in and grant notification permission. The device must have Google Play services. Keep the Critical ward alerts notification channel enabled with sound.

Registration is scoped to the signed-in session and expires with it. The backend respects existing ward access controls and excludes revoked sessions from future sends. Push notifications contain a generic alert message.

## Verify on Android

In a test ward, open the app once, sign in, allow notifications, then return to the home screen or remove the app from Recents. Trigger a new critical alert on a test bed. Confirm the phone shows the notification and plays the alarm sound, and tapping the notification opens the app. Repeat with the screen locked. Use Android notification settings to check the sound if permission was previously denied.

This is an Android notification sound. Android notification settings and Do Not Disturb apply. After Android Settings Force stop, reopen the app to resume FCM delivery.
