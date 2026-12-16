"""
highh dev — lead processor

Watches the Firestore `leads` collection in real time. For every new lead
created by the app's "Interested? Request a Call" button, it:

  1. Generates a short reference code (e.g. HD-260703-4821)
  2. Places an automated follow-up call to the lead's phone via Twilio
  3. Logs the lead to a local CSV file
  4. Writes the code + call status back to Firestore, which the app
     is already watching, so the code appears live on the person's screen

Run it as a long-lived process:

    python lead_processor.py

Requires serviceAccountKey.json (same one used by admin-cli) and a
Twilio account. See .env.example for the required environment variables.
"""

import csv
import os
import random
import threading
import time
from datetime import datetime
from pathlib import Path

from dotenv import load_dotenv
import firebase_admin
from firebase_admin import credentials, firestore
from twilio.base.exceptions import TwilioRestException
from twilio.rest import Client as TwilioClient

load_dotenv()

CREDENTIALS_PATH = os.getenv("GOOGLE_APPLICATION_CREDENTIALS", "../admin-cli/serviceAccountKey.json")
TWILIO_ACCOUNT_SID = os.getenv("TWILIO_ACCOUNT_SID", "")
TWILIO_AUTH_TOKEN = os.getenv("TWILIO_AUTH_TOKEN", "")
TWILIO_FROM_NUMBER = os.getenv("TWILIO_FROM_NUMBER", "")
CALL_MESSAGE = os.getenv(
    "CALL_MESSAGE",
    "Hi, thanks for your interest in highh dev. Our team will reach out to you shortly.",
)
CSV_PATH = Path(os.getenv("LEADS_CSV_PATH", "leads.csv"))
HEARTBEAT_PATH = Path(os.getenv("HEARTBEAT_PATH", "heartbeat.txt"))

CSV_HEADERS = ["code", "name", "phone", "status", "created_at", "processed_at"]
_csv_lock = threading.Lock()


def init_firebase():
    if not Path(CREDENTIALS_PATH).exists():
        raise FileNotFoundError(
            f"Service account key not found at {CREDENTIALS_PATH}. "
            "Set GOOGLE_APPLICATION_CREDENTIALS in .env or copy the key there."
        )
    cred = credentials.Certificate(CREDENTIALS_PATH)
    firebase_admin.initialize_app(cred)
    return firestore.client()


def init_twilio():
    if not (TWILIO_ACCOUNT_SID and TWILIO_AUTH_TOKEN and TWILIO_FROM_NUMBER):
        print(
            "[warn] Twilio credentials are not fully set — calls will be skipped, "
            "leads will still get a code and be logged to CSV."
        )
        return None
    return TwilioClient(TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN)


def generate_lead_code() -> str:
    date_part = datetime.now().strftime("%y%m%d")
    random_part = random.randint(1000, 9999)
    return f"HD-{date_part}-{random_part}"


def ensure_csv_header():
    if not CSV_PATH.exists():
        with open(CSV_PATH, "w", newline="", encoding="utf-8") as f:
            writer = csv.writer(f)
            writer.writerow(CSV_HEADERS)


def append_to_csv(row: dict):
    ensure_csv_header()
    with _csv_lock:
        with open(CSV_PATH, "a", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=CSV_HEADERS)
            writer.writerow(row)


def place_call(twilio_client, phone: str) -> str:
    """Returns 'called', 'call_failed', or 'skipped' (no Twilio configured)."""
    if twilio_client is None:
        return "skipped"
    try:
        twiml = f"<Response><Say>{CALL_MESSAGE}</Say></Response>"
        twilio_client.calls.create(to=phone, from_=TWILIO_FROM_NUMBER, twiml=twiml)
        return "called"
    except TwilioRestException as e:
        print(f"[error] Twilio call to {phone} failed: {e}")
        return "call_failed"
    except Exception as e:
        print(f"[error] Unexpected error calling {phone}: {e}")
        return "call_failed"


def process_lead(db, twilio_client, doc_id: str, data: dict):
    name = data.get("name", "")
    phone = data.get("phone", "")
    print(f"[lead] New lead: {name} ({phone})")

    code = generate_lead_code()
    status = place_call(twilio_client, phone)

    db.collection("leads").document(doc_id).update({
        "code": code,
        "status": status,
        "processedAt": firestore.SERVER_TIMESTAMP,
    })

    append_to_csv({
        "code": code,
        "name": name,
        "phone": phone,
        "status": status,
        "created_at": datetime.now().isoformat(timespec="seconds"),
        "processed_at": datetime.now().isoformat(timespec="seconds"),
    })

    print(f"[lead] Processed {name} -> code={code}, status={status}")


def watch_leads(db, twilio_client):
    """Listens for new, unprocessed leads (status == 'new') and processes each once."""
    processing = set()

    def on_snapshot(col_snapshot, changes, read_time):
        for change in changes:
            if change.type.name not in ("ADDED", "MODIFIED"):
                continue
            doc = change.document
            data = doc.to_dict()
            if data.get("status") != "new":
                continue
            if doc.id in processing:
                continue
            processing.add(doc.id)
            try:
                process_lead(db, twilio_client, doc.id, data)
            except Exception as e:
                print(f"[error] Failed to process lead {doc.id}: {e}")
            finally:
                processing.discard(doc.id)

    query = db.collection("leads").where("status", "==", "new")
    query.on_snapshot(on_snapshot)
    print("[ready] Watching for new leads... (Ctrl+C to stop)")

    try:
        while True:
            HEARTBEAT_PATH.write_text(datetime.now().isoformat())
            time.sleep(1)
    except KeyboardInterrupt:
        print("\n[stopped] Lead processor shut down.")


if __name__ == "__main__":
    firestore_db = init_firebase()
    twilio = init_twilio()
    ensure_csv_header()
    watch_leads(firestore_db, twilio)
