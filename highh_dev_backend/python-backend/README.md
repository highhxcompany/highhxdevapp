# highh dev — lead processor (Python)

Watches the app's "Interested? Request a Call" button in real time and:
1. Generates a reference code (`HD-YYMMDD-XXXX`)
2. Places an automated Twilio call to the lead's number
3. Logs everything to `leads.csv`
4. Writes the code back to Firestore — the app is already watching that doc, so the code appears on the person's screen within a second or two

## Setup

1. `cd python-backend`
2. `python3 -m venv venv && source venv/bin/activate` (Windows: `venv\Scripts\activate`)
3. `pip install -r requirements.txt`
4. `cp .env.example .env` and fill in:
   - `GOOGLE_APPLICATION_CREDENTIALS` — path to a Firebase service account key (reuse `admin-cli/serviceAccountKey.json` or copy it here)
   - `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`, `TWILIO_FROM_NUMBER` — from [console.twilio.com](https://console.twilio.com). A Twilio trial account works for testing but can only call verified numbers.
   - `CALL_MESSAGE` — what gets spoken when the call connects
5. Run it:
   ```
   python lead_processor.py
   ```
   Leave this running (on a small VM, Render background worker, Railway, etc. for production — not just your laptop) so leads get processed as they come in.

## What it does, step by step

1. Someone taps **"Interested? Request a Call"** in the app, enters name + phone.
2. The app writes a doc to Firestore's `leads` collection with `status: "new"`.
3. `lead_processor.py` picks it up instantly via a Firestore real-time listener.
4. It generates a code, calls Twilio to ring the number and speak `CALL_MESSAGE`, appends a row to `leads.csv`, then updates the Firestore doc with the code and call result (`called` / `call_failed` / `skipped` if Twilio isn't configured).
5. The app, still watching that doc, shows the code and status live.

## leads.csv columns

| column | meaning |
|---|---|
| code | Generated reference code |
| name | Lead's name |
| phone | Lead's phone number |
| status | `called`, `call_failed`, or `skipped` |
| created_at | When the row was written |
| processed_at | When the call was attempted |

## Notes
- Twilio trial accounts can only call numbers you've verified in their console — upgrade to a paid account to call any number.
- If Twilio env vars are left blank, the processor still runs — it just skips the call, assigns a code, and logs to CSV (`status: skipped`). Useful for testing the Flutter → Firestore → CSV path without a Twilio account yet.
- This script needs to be running continuously to catch new leads — it's not a one-shot script. Running it on your laptop means leads stop getting called the moment your laptop sleeps or closes, with no error shown anywhere in the app — deploy it properly instead:

### Deploying as a supervised background service

```
sudo cp highh-lead-processor.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now highh-lead-processor
```
Edit the paths in `highh-lead-processor.service` first to match where you actually deploy this. `Restart=always` means it comes back up automatically after a crash or server reboot.

### Detecting a silent death

The processor writes a heartbeat timestamp to `heartbeat.txt` every second while running. `healthcheck.py` checks that file's age and exits non-zero if it's stale — wire it into a cron job + your own alerting (email, Slack webhook, an uptime-check service):
```
python healthcheck.py --max-age 120
```
Without this, the failure mode is silent: the app never shows an error (leads just don't get called), so you'd only find out when a lead complains.
