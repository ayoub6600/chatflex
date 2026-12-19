#!/usr/bin/env python3
"""
Libo: read-only export of Libyan-dialect text from our other apps (Taxista, Otlop, FaceCar).

It connects to one app's MySQL database, runs SELECT queries only inside a READ ONLY
transaction, removes personal data, and writes JSON Lines files for training Libo:

  dialogs.jsonl   {"app", "kind", "turns": [{"speaker": "customer|support|driver|store|a..z", "text"}]}
  texts.jsonl     {"app", "kind", "text"}      single texts: complaints, reviews, ratings
  replies.jsonl   {"app", "kind", "text"}      company-written canned replies
  stats.json      counts

Usage (DB credentials come from the environment, never from the command line):
  DB_HOST=127.0.0.1 DB_PORT=3306 DB_DATABASE=... DB_USERNAME=... DB_PASSWORD=... \
    python3 export_app_text.py --app taxista --out /tmp/libo-taxista

Prefer a read-only DB user, or a restored backup copy. Images, audio and video are never exported.
Never commit the output: it is derived from customer messages.
Requires: pip install pymysql
"""
import argparse
import json
import os
import re
import string
import sys
from collections import defaultdict
from pathlib import Path

PLACEHOLDERS = {
    "name": "[اسم]", "phone": "[رقم_هاتف]", "email": "[ايميل]",
    "link": "[رابط]", "number": "[رقم]", "address": "[عنوان]",
}
ARABIC_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹", "01234567890123456789")
LETTER = r"[^\W\d_]"


class Scrubber:
    """Same rules as ChatFlex's App\\Domains\\Libo\\PiiScrubber."""

    def __init__(self, names=()):
        parts = {}
        for name in names:
            for part in str(name or "").split():
                if len(part) >= 3 and not part.isdigit():
                    parts[part.lower()] = part
        ordered = sorted(parts.values(), key=len, reverse=True)
        self.name_re = None
        if ordered:
            alt = "|".join(re.escape(p) for p in ordered)
            self.name_re = re.compile(rf"(?<!{LETTER})(?:{alt})(?!{LETTER})", re.IGNORECASE)

    def scrub(self, text):
        t = str(text or "").translate(ARABIC_DIGITS)
        t = re.sub(r"[\w.+-]+@[\w-]+(\.[\w-]+)+", PLACEHOLDERS["email"], t)
        t = re.sub(r"\b(?:https?://|www\.)\S+", PLACEHOLDERS["link"], t, flags=re.IGNORECASE)
        t = re.sub(r"(?<!\d)(?:\+|00)?\d{1,3}?[\s.-]?\(?\d{2,3}\)?[\s.-]?\d{3}[\s.-]?\d{3,4}(?!\d)", PLACEHOLDERS["phone"], t)
        t = re.sub(r"(?<!\d)0?9[1-5][\s.-]?\d{3}[\s.-]?\d{4}(?!\d)", PLACEHOLDERS["phone"], t)
        t = re.sub(r"(?<!\d)\d(?:[\s-]?\d){5,}(?!\d)", PLACEHOLDERS["number"], t)
        t = re.sub(r"((?:عنواني|عنوانه|عنوانها|العنوان|ساكن في|ساكنة في|نسكن في|بيتنا في|بيتي في|حي|شارع)\s*[:：]?\s*)([^\n،,.!؟?]{2,60})",
                   lambda m: m.group(1) + PLACEHOLDERS["address"], t)
        if self.name_re:
            t = self.name_re.sub(PLACEHOLDERS["name"], t)
        return t.strip()

    @staticmethod
    def useless(text):
        left = text
        for p in PLACEHOLDERS.values():
            left = left.replace(p, "")
        return len(re.sub(r"[\s\W_]+", "", left)) < 2


# Each app: the queries that read its text. Dialog queries return (thread, speaker, text) ordered by thread, time.
APPS = {
    "taxista": {
        "names": ["SELECT name FROM users", "SELECT CONCAT_WS(' ', first_name, last_name) FROM drivers", "SELECT name FROM drivers"],
        "dialogs": {
            "rider_driver_chat": "SELECT request_id, CASE from_type WHEN 1 THEN 'customer' ELSE 'driver' END, message "
                                 "FROM chats WHERE message IS NOT NULL AND message <> '' ORDER BY request_id, created_at",
            "support_chat": "SELECT m.chat_id, CASE WHEN m.from_id = c.user_id THEN 'customer' ELSE 'support' END, m.message "
                            "FROM chat_messages m JOIN chat c ON c.id = m.chat_id "
                            "WHERE m.message IS NOT NULL AND m.message <> '' AND COALESCE(m.is_system_reply, 0) = 0 ORDER BY m.chat_id, m.id",
            # Drivers' live (LiveKit rooms): written comments, without hidden ones and «كابتن تاكسيستا» bot answers.
            "live_comments": "SELECT room_id, user_id, body FROM live_messages "
                             "WHERE hidden_at IS NULL AND bot_rule_id IS NULL AND body IS NOT NULL AND body <> '' ORDER BY room_id, id",
            # What was said aloud in a live, once speech-to-text fills live_transcripts (skipped until the table exists).
            "live_speech": "SELECT live_id, speaker_user_id, text FROM live_transcripts "
                           "WHERE text IS NOT NULL AND text <> '' ORDER BY live_id, started_ms, id",
        },
        "texts": {
            "complaint": "SELECT description FROM complaints WHERE deleted_at IS NULL",
            "review": "SELECT comment FROM reviews WHERE comment IS NOT NULL",
            "trip_rating": "SELECT comment FROM request_ratings WHERE comment IS NOT NULL",
        },
        "replies": {
            "quick_reply": "SELECT body FROM chat_quick_replies WHERE active = 1 AND deleted_at IS NULL",
            "auto_reply": "SELECT response_body FROM chat_auto_reply_rules",
        },
    },
    "otlop": {
        "names": ["SELECT name FROM users", "SELECT CONCAT_WS(' ', f_name, l_name) FROM users", "SELECT name FROM stores"],
        "dialogs": {
            "store_chat": "SELECT thread_id, sender_type, message FROM chat_messages "
                          "WHERE message IS NOT NULL AND message <> '' ORDER BY thread_id, id",
        },
        "texts": {"review": "SELECT comment FROM reviews WHERE comment IS NOT NULL"},
        "replies": {},
    },
    "facecar": {
        "names": ["SELECT name FROM users", "SELECT name FROM companies"],
        "dialogs": {
            # Speakers are labelled a/b by order of appearance in each chat.
            "customer_chat": "SELECT chat_id, sender_id, body FROM chat_messages WHERE body IS NOT NULL AND body <> '' ORDER BY chat_id, id",
            "purchase_offer_chat": "SELECT purchase_offer_id, sender_id, message FROM purchase_offer_messages "
                                   "WHERE event_type = 'message' AND message IS NOT NULL AND message <> '' ORDER BY purchase_offer_id, id",
        },
        "texts": {
            "complaint": "SELECT body FROM complaints",
            "review": "SELECT comment FROM company_reviews WHERE comment IS NOT NULL",
        },
        "replies": {"complaint_reply": "SELECT reply FROM complaints WHERE reply IS NOT NULL"},
    },
}
NAMED_SPEAKERS = {"customer", "support", "driver", "store"}


def connect():
    import pymysql
    conn = pymysql.connect(
        host=os.environ.get("DB_HOST", "127.0.0.1"), port=int(os.environ.get("DB_PORT", "3306")),
        user=os.environ["DB_USERNAME"], password=os.environ.get("DB_PASSWORD", ""),
        database=os.environ["DB_DATABASE"], charset="utf8mb4", autocommit=False,
    )
    with conn.cursor() as cur:
        cur.execute("SET SESSION TRANSACTION READ ONLY")
        cur.execute("START TRANSACTION READ ONLY")
    return conn


def rows(conn, sql):
    if not sql.lstrip().upper().startswith("SELECT"):
        raise ValueError("only SELECT queries are allowed")
    with conn.cursor() as cur:
        try:
            cur.execute(sql)
        except Exception as exc:  # a table or column this app's version lacks
            print(f"  skipped: {exc.args[-1] if exc.args else exc}", file=sys.stderr)
            return
        while True:
            batch = cur.fetchmany(2000)
            if not batch:
                return
            yield from batch


def build_dialogs(raw, scrubber):
    """raw: iterable of (thread, speaker, text) ordered by thread. Merges consecutive lines of one speaker."""
    threads = defaultdict(list)
    order = []
    for thread, speaker, text in raw:
        if thread not in threads:
            order.append(thread)
        threads[thread].append((speaker, text))
    for thread in order:
        labels = {}
        turns = []
        for speaker, text in threads[thread]:
            clean = scrubber.scrub(text)
            if scrubber.useless(clean):
                continue
            if str(speaker) in NAMED_SPEAKERS:
                label = str(speaker)
            else:
                # a, b, c... per thread (a live has many speakers); past 26 they share "z"
                label = labels.setdefault(speaker, string.ascii_lowercase[min(len(labels), 25)])
            if turns and turns[-1]["speaker"] == label:
                turns[-1]["text"] += "\n" + clean
            else:
                turns.append({"speaker": label, "text": clean})
        if len(turns) >= 2:
            yield turns


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--app", required=True, choices=sorted(APPS))
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    spec = APPS[args.app]
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    conn = connect()

    names = []
    for sql in spec["names"]:
        names.extend(r[0] for r in rows(conn, sql) if r and r[0])
    scrubber = Scrubber(names)
    stats = {"app": args.app, "files": {}}

    with open(out / "dialogs.jsonl", "w", encoding="utf-8") as f:
        count = 0
        for kind, sql in spec["dialogs"].items():
            for turns in build_dialogs(rows(conn, sql), scrubber):
                f.write(json.dumps({"app": args.app, "kind": kind, "turns": turns}, ensure_ascii=False) + "\n")
                count += 1
        stats["files"]["dialogs"] = count

    for file, section in (("texts", "texts"), ("replies", "replies")):
        with open(out / f"{file}.jsonl", "w", encoding="utf-8") as f:
            count = 0
            seen = set()
            for kind, sql in spec[section].items():
                for (text,) in rows(conn, sql):
                    clean = scrubber.scrub(text)
                    if scrubber.useless(clean) or clean in seen:
                        continue
                    seen.add(clean)
                    f.write(json.dumps({"app": args.app, "kind": kind, "text": clean}, ensure_ascii=False) + "\n")
                    count += 1
            stats["files"][file] = count

    conn.rollback()
    conn.close()
    (out / "stats.json").write_text(json.dumps(stats, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(stats, ensure_ascii=False))


if __name__ == "__main__":
    main()
