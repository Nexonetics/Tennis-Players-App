# FCM Push Notifications — Backend Requirements Document

## 1. Overview
The Flutter mobile app (`frontend/`) is integrated with Firebase Cloud Messaging (FCM) under Firebase Project **`sports-app-bd767`** to deliver push notifications for:
- **Latest Rankings Updates** (Tennis, Table Tennis, Football, Basketball)
- **College Basketball Odds Updates** (e.g., after scheduled daily refreshes in `app/scheduled.py`)
- **General Sports Updates & Alerts**

The mobile app subscribes to broadcast **FCM topics** on startup and also sends its **FCM device token** to the backend so the backend can support both **topic-based broadcasts** and **targeted device/user notifications**.

---

## 2. What You Need From the Firebase Console (Credentials & Config)
Ask the Firebase project owner to share the following from the **Firebase Console** (`sports-app-bd767`):

1. **Firebase Service Account Private Key (JSON)**
   - Location: *Firebase Console → Project Settings (⚙️) → Service accounts → Firebase Admin SDK → Generate new private key*.
   - **Security**: Never commit this JSON file to Git. Store it in AWS Secrets Manager / SSM Parameter Store (for Lambda) or as a base64-encoded / JSON string environment variable (`FIREBASE_SERVICE_ACCOUNT_JSON`) or a gitignored file path (`GOOGLE_APPLICATION_CREDENTIALS`).
2. **Firebase Project ID**: `sports-app-bd767`
3. **iOS APNs Note**: The APNs `.p8` key is uploaded directly to *Firebase Console → Project Settings → Cloud Messaging → Apple app configuration* by the mobile/Firebase admin. The backend does **not** need APNs credentials directly—`firebase-admin` handles both Android and iOS through FCM.

---

## 3. Python Dependencies
Add `firebase-admin` to:
- `backend/requirements.txt`
- `backend/requirements-lambda.txt`

---

## 4. Database Schema (`device_tokens` table)
Create a SQLAlchemy model (e.g. `app/models/device_token.py`) and migration/table creation script:

| Column | Type | Constraints | Description |
| :--- | :--- | :--- | :--- |
| `id` | `Integer` | Primary Key, Auto-increment | Row ID |
| `token` | `String(512)` | `Unique`, `Not Null`, Indexed | FCM device registration token |
| `platform` | `String(20)` | `Not Null` (`"android"` \| `"ios"`) | Client OS |
| `topics` | `JSON` / `Text` | Nullable | Subscribed topic list (e.g. `["all_updates", ...]`) |
| `user_id` | `Integer` | Nullable, FK → `users.id` | Optional link if user is authenticated |
| `is_active` | `Boolean` | Default `True`, Indexed | Set `False` on `UnregisteredError` |
| `created_at` | `DateTime(timezone=True)` | Server default `now()` | First registration timestamp |
| `updated_at` | `DateTime(timezone=True)` | On update `now()` | Last token refresh/sync |

---

## 5. Required REST API Endpoints
Mount a new router (e.g. `app/api/endpoints/notifications.py`) under `/api/notifications` in `app/main.py`:

### 5.1 `POST /api/notifications/register-token`
Called automatically by the Flutter app (`NotificationService`) on startup and whenever FCM rotates the device token.

- **Request Body**:
  ```json
  {
    "token": "fcm_device_token_string",
    "platform": "android",
    "topics": [
      "all_updates",
      "rankings_tennis",
      "rankings_table_tennis",
      "rankings_football",
      "rankings_basketball",
      "college_odds_updates"
    ]
  }
  ```
- **Behavior**:
  - Upsert by `token`: if the token exists, update `platform`, `topics`, `is_active = True`, and `updated_at`.
  - If new, insert row with `is_active = True`.
  - Return `200 OK` with `{"status": "registered"}`.

### 5.2 `DELETE /api/notifications/unregister-token`
Called on logout or when a user disables notifications.
- **Request Body**: `{"token": "fcm_device_token_string"}`
- **Behavior**: Mark `is_active = False` (or delete row). Return `200 OK`.

### 5.3 `POST /api/notifications/send` *(Admin / Internal only)*
Protected by an admin API key / internal auth check. Allows triggering manual or webhook-based notifications.
- **Request Body**:
  ```json
  {
    "topic": "rankings_tennis",
    "title": "ATP & WTA Rankings Updated",
    "body": "Latest weekly tennis rankings are now live!",
    "data": {
      "type": "ranking_update",
      "sport": "tennis"
    }
  }
  ```

---

## 6. FCM Topics & Data Payload Contract (Flutter App Routing)
The Flutter app subscribes to the following topics by default and routes notification taps based on `data`:

### 6.1 Subscribed Topics
| Topic Name | Purpose |
| :--- | :--- |
| `all_updates` | Global announcements & app-wide updates |
| `rankings_tennis` | Tennis ranking updates |
| `rankings_table_tennis` | Table Tennis ranking updates |
| `rankings_football` | Football national team ranking updates |
| `rankings_basketball` | Basketball ranking updates |
| `college_odds_updates` | College Basketball odds refresh & alerts |

### 6.2 Payload Structure
Always include **both** `notification` (for OS system tray display when backgrounded/terminated) and `data` (all values **must be strings** per FCM spec) for deep-link navigation:

```json
{
  "notification": {
    "title": "Tennis Rankings Updated",
    "body": "Check out the latest ATP & WTA top movers."
  },
  "data": {
    "type": "ranking_update",
    "sport": "tennis",
    "updated_at": "2026-12-16T06:00:00Z"
  },
  "android": {
    "priority": "high",
    "notification": {
      "channel_id": "sports_updates_channel"
    }
  },
  "apns": {
    "payload": {
      "aps": {
        "sound": "default"
      }
    }
  }
}
```

### 6.3 Supported `data` Values in Flutter
- `data.type`:
  - `"ranking_update"` → Navigates to **Rankings** tab (`index 0`).
  - `"odds_update"` → Navigates to **College Odds** tab (`index 3`).
- `data.sport` *(optional, used with `ranking_update`)*:
  - `"tennis"` | `"table_tennis"` | `"football"` | `"basketball"`

---

## 7. Backend Trigger Points
1. **Scheduled Odds Refresh (`app/scheduled.py` → `refresh_college_basketball`)**:
   - After `college_basketball_service.refresh(db)` succeeds and new odds are persisted, send an FCM message to topic `college_odds_updates` with `data: {"type": "odds_update"}`.
2. **Ranking Scraper / Data Sync Jobs**:
   - Whenever new ranking data is ingested for a sport, send an FCM message to the corresponding `rankings_<sport>` topic with `data: {"type": "ranking_update", "sport": "<sport>"}`.
3. **Odds Alerts (`app/api/endpoints/odds_alerts.py`)**:
   - For user-specific alerts, query `device_tokens` for the target `user_id` (`is_active = True`) and send via `messaging.send_each_for_multicast(...)` (batch size max 500 tokens per call).

---

## 8. Error Handling & Token Lifecycle
- Initialize `firebase_admin` **once** at module/app startup (guard with `if not firebase_admin._apps:`) to avoid duplicate-app errors across warm AWS Lambda invocations.
- When sending to device tokens via `send_each_for_multicast`, inspect each `SendResponse`:
  - If `resp.exception` is `UnregisteredError` or `InvalidArgumentError`, mark that token `is_active = False` in `device_tokens` so dead tokens are not retried.
- Log FCM message IDs and failure counts to CloudWatch for observability.
