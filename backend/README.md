# Backend Setup & Execution Guide

Step-by-step guide to running the FastAPI backend locally for development and testing.

---

## 📋 Prerequisites

- **Python 3.9+** (Python 3.10, 3.11, or 3.12 recommended)
- **pip** (Python package installer)
- **SQLite** (bundled with Python by default) or **PostgreSQL** (optional)

---

## 🚀 Step-by-Step Instructions

### Step 1: Navigate to the Backend Directory
From the root of the project repository, change directory into `backend`:
```bash
cd backend
```

### Step 2: Set Up a Virtual Environment (Recommended)
Create and activate a isolated Python virtual environment to manage dependencies.

- **Linux / macOS:**
  ```bash
  python3 -m venv venv
  source venv/bin/activate
  ```

- **Windows (PowerShell / Command Prompt):**
  ```powershell
  python -m venv venv
  venv\Scripts\activate
  ```

### Step 3: Install Required Dependencies
Install the required packages using `requirements.txt`:
```bash
pip install -r requirements.txt
```

### Step 4: Configure Environment Variables
Ensure a `.env` file exists in the `backend/` folder with your database connection configuration.

- **Default (SQLite Local Database):**
  ```env
  DATABASE_URL=sqlite:///./tennis.db
  ```

- **Optional (External PostgreSQL Database):**
  ```env
  DATABASE_URL=postgresql://<user>:<password>@<host>:<port>/<dbname>?sslmode=require
  ```

### Step 5: Run the Server
Start the FastAPI server using `uvicorn` with hot-reloading enabled for development:

```bash
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Alternatively, run via python module:
```bash
python -m uvicorn app.main:app --reload --port 8000
```

---

## 🌐 Verifying Execution

Once the server starts up, you can check the API endpoints in your browser:

- **API Base URL:** `http://localhost:8000/`
- **Interactive Swagger Docs:** `http://localhost:8000/docs`
- **Alternative ReDoc Docs:** `http://localhost:8000/redoc`

---

## 🧪 Running Backend Tests

To run the test suite using `pytest`:

```bash
PYTHONPATH=. pytest
```
*(Or `./venv/bin/pytest` if using virtualenv)*

---

## 🛠️ Common Endpoints Summary

- `GET /` - Root health check
- `POST /auth/register`, `POST /auth/login`, `GET /auth/me`, `POST /auth/logout` - Website accounts (send the login `token` as `Authorization: Bearer <token>`)
- `GET /odds-alerts`, `POST /odds-alerts`, `DELETE /odds-alerts/{id}` - Moneyline alerts on College Odds teams (signed in)
- `GET /players` - Tennis players listing & search
- `GET /tt-players` - Table Tennis players
- `GET /football-national-teams` - Football National Teams
- `GET /basketball-clubs` - Basketball Clubs

---

## 👤 Website Accounts

Sign-up / login for the website (`web/src/lib/auth.ts`). Accounts live in the existing `users` table; sessions in `auth_sessions`.

```bash
python create_auth_tables.py                                  # once per database (Lambda runs with AUTO_CREATE_TABLES=0)
python create_user.py --name "Alex Demo" --email alex@example.com   # prints a generated password
```

## 🔔 Odds Alerts (College Odds)

Signed-in users pick teams and a moneyline (e.g. `+100`); when the odds have a team at that price or better for an upcoming game, they get one email per game. Checked after every odds pull (`college_basketball_service.refresh`: the daily scheduled pull and the admin button) and right after an alert is saved.

```bash
python create_odds_alert_tables.py   # once per database
```

Environment (backend `.env` locally; Lambda function configuration in production):

- `GMAIL_USER`, `GMAIL_APP_PASSWORD` — Gmail account + app password used to send alert emails (without them, alerts save but no email is sent)
- `SITE_URL` — public site URL for links in the emails, e.g. `https://nexonetics.github.io/Tennis-Players-App` (this branch's preview: `.../previews/next-feature-new-db-integration`)
