"""
highh dev — lead processor healthcheck

lead_processor.py writes a heartbeat timestamp to heartbeat.txt every
second while it's running. This script checks that file's age and exits
non-zero if it's stale — meaning the processor has died, frozen, or was
never started. That non-zero exit is what makes this useful: point any
monitoring you already have (a cron job + email, a systemd OnFailure=
unit, an uptime-check service hitting a tiny wrapper endpoint) at it.

Usage:
    python healthcheck.py                  # exits 0 if healthy, 1 if not
    python healthcheck.py --max-age 120     # custom staleness threshold

Suggested cron entry (checks every 5 minutes, mails on failure via the
system's `mail` command — swap for your own alerting):
    */5 * * * * cd /path/to/python-backend && python healthcheck.py || echo "highh dev lead processor is down" | mail -s "ALERT" you@example.com
"""

import argparse
import os
import sys
from datetime import datetime
from pathlib import Path

HEARTBEAT_PATH = Path(os.getenv("HEARTBEAT_PATH", "heartbeat.txt"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--max-age", type=int, default=60, help="Max heartbeat age in seconds before considered unhealthy.")
    args = parser.parse_args()

    if not HEARTBEAT_PATH.exists():
        print(f"UNHEALTHY: {HEARTBEAT_PATH} doesn't exist — lead_processor.py has likely never run.")
        sys.exit(1)

    try:
        last_beat = datetime.fromisoformat(HEARTBEAT_PATH.read_text().strip())
    except ValueError:
        print(f"UNHEALTHY: {HEARTBEAT_PATH} contents are unreadable.")
        sys.exit(1)

    age_seconds = (datetime.now() - last_beat).total_seconds()
    if age_seconds > args.max_age:
        print(f"UNHEALTHY: last heartbeat was {age_seconds:.0f}s ago (max {args.max_age}s).")
        sys.exit(1)

    print(f"HEALTHY: last heartbeat {age_seconds:.0f}s ago.")
    sys.exit(0)


if __name__ == "__main__":
    main()
