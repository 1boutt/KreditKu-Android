import base64
import hashlib
import json
import logging
import os
import re
import time
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from collections import defaultdict, deque
from datetime import datetime, timezone
from urllib.parse import urlencode, urlsplit

import requests
import websocket
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

from bbma_engine import Candle as StrategyCandle, evaluate_all as evaluate_bbma_all, trend_of

logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"), format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("gain-family-worker")

SYMBOL = os.getenv("EXN_INSTRUMENT", "XAUUSD")
TIMEFRAMES = {"M15": 900, "H1": 3600, "H4": 14400}
CHART_TIMEFRAMES = {"M1": 60, "M5": 300, "M15": 900, "M30": 1800, "H1": 3600, "H4": 14400, "D1": 86400}
WORKER_NAME = "exness-xauusd"


def required(name):
    value = os.getenv(name)
    if not value:
        raise RuntimeError(f"Missing required environment variable: {name}")
    return value


def b64url(raw):
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def load_signing_key(value):
    value = value.strip()
    if value.startswith("-----BEGIN PRIVATE KEY-----"):
        key = serialization.load_pem_private_key(value.encode(), password=None)
        if not isinstance(key, Ed25519PrivateKey):
            raise ValueError("Exness signing key must be Ed25519")
        return key
    if not re.fullmatch(r"[0-9a-fA-F]{128}", value):
        raise ValueError("EXN_PRIVATE_KEY must be 128 hex characters or PKCS#8 PEM")
    raw = bytes.fromhex(value)
    key = Ed25519PrivateKey.from_private_bytes(raw[:32])
    public = key.public_key().public_bytes(
        serialization.Encoding.Raw, serialization.PublicFormat.Raw
    )
    if public != raw[32:]:
        raise ValueError("Exness private key public half does not match seed")
    return key


def https_origin(value):
    parsed = urlsplit(value)
    if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password:
        raise ValueError("Expected HTTPS URL without embedded credentials")
    if parsed.path not in ("", "/") or parsed.query or parsed.fragment:
        raise ValueError("Expected a base URL without path/query/fragment")
    return f"https://{parsed.netloc}"


class ExnessReadOnly:
    def __init__(self):
        self.api_key = required("EXN_API_KEY")
        self.account_id = required("EXN_ACCOUNT_ID")
        if not re.fullmatch(r"[1-9][0-9]*", self.account_id) or int(self.account_id) > 2**64 - 1:
            raise ValueError("EXN_ACCOUNT_ID must be a positive uint64")
        self.gateway = https_origin(required("EXN_DISCOVERY_BASE_URL"))
        self.key = load_signing_key(required("EXN_PRIVATE_KEY"))
        self.access_point = None

    def headers(self, path):
        timestamp = int(time.time() * 1000)
        payload = json.dumps({
            "api_key": self.api_key,
            "idempotency_key": "",
            "timestamp": timestamp,
            "sign_version": 1,
            "method": "GET",
            "path": path,
            "body_hash": b64url(hashlib.sha256(b"").digest()),
        }, separators=(",", ":"), ensure_ascii=False).encode()
        return {
            "EXN-API-KEY": self.api_key,
            "EXN-IDEMPOTENCY-KEY": "",
            "EXN-TIMESTAMP": str(timestamp),
            "EXN-SIGN-VERSION": "1",
            "EXN-DATA": b64url(payload),
            "EXN-SIGN": b64url(self.key.sign(payload)),
            "User-Agent": "GainFamilySignals/1.0",
        }

    def get(self, host, path):
        # Exness may rate-limit historical requests. Retry 429/5xx with bounded
        # backoff and honor Retry-After without spinning/restarting the worker.
        for attempt in range(5):
            response = requests.get(
                host + path, headers=self.headers(path), timeout=20,
                allow_redirects=False,
            )
            if response.ok:
                return response.json()
            if response.status_code not in (429, 500, 502, 503, 504) or attempt == 4:
                raise RuntimeError(
                    f"Exness request failed HTTP {response.status_code}: "
                    f"{(response.text or '')[:300]}"
                )
            retry_after = response.headers.get("Retry-After", "")
            try:
                delay = float(retry_after)
            except (TypeError, ValueError):
                delay = min(2 ** attempt * 3, 30)
            time.sleep(max(1.0, min(delay, 60.0)))
        raise RuntimeError("Exness request retries exhausted")

    def connect(self):
        discovery = self.get(self.gateway, f"/v1/trading/access-point?account_id={self.account_id}")
        self.access_point = https_origin(discovery.get("access_point", ""))
        # Read-only account request verifies key, account scope, signature and access point.
        self.get(self.access_point, f"/v1/configuration/accounts/{self.account_id}/account")
        limits = self.get(self.access_point, f"/v1/configuration/accounts/{self.account_id}/limits")
        methods = limits.get("limits", {}).get("rest", {}).get("methods", [])
        candle_method = next((item for item in methods
                              if item.get("api_operation_id") == "getCandleHistory"
                              or item.get("path", "").endswith("/market-data/accounts/{account_id}/candles")), None)
        shape_limits = (candle_method or {}).get("limits") or {}
        self.max_candles_per_request = shape_limits.get("max_candles_per_request")
        if not isinstance(self.max_candles_per_request, int) or self.max_candles_per_request < 1:
            self.max_candles_per_request = 0
            log.warning("Exness did not return max_candles_per_request; historical backfill is disabled")
        log.info("Exness Trading API read-only account verification succeeded; candle request limit=%s",
                 self.max_candles_per_request or "not supplied")

    def websocket_headers(self, path):
        return [f"{key}: {value}" for key, value in self.headers(path).items()]

    def candle_history(self, timeframe, count=120, from_epoch=None, to_epoch=None):
        if self.access_point is None:
            raise RuntimeError("Exness access point is not initialized")
        seconds = CHART_TIMEFRAMES[timeframe]
        current_open = int(time.time()) - (int(time.time()) % seconds)
        if from_epoch is None:
            from_epoch = current_open - abs(int(count)) * seconds
        params = {
            "instrument": SYMBOL,
            "price_type": "both",
            "timeframe": timeframe,
            "from": datetime.fromtimestamp(int(from_epoch), timezone.utc).isoformat(),
        }
        if to_epoch is not None:
            params["to"] = datetime.fromtimestamp(int(to_epoch), timezone.utc).isoformat()
        else:
            params["count"] = str(int(count))
        path = f"/v1/market-data/accounts/{self.account_id}/candles?{urlencode(params)}"
        return self.get(self.access_point, path)


class CandleAggregator:
    def __init__(self):
        self.current = {}

    def add(self, price, timestamp):
        closed = []
        epoch = int(timestamp.timestamp())
        for timeframe, seconds in TIMEFRAMES.items():
            start = epoch - (epoch % seconds)
            key = (timeframe, start)
            candle = self.current.get(timeframe)
            if candle is None:
                self.current[timeframe] = {
                    "start": start, "open": price, "high": price,
                    "low": price, "close": price, "ticks": 1,
                }
                continue
            if start < candle["start"]:
                # Ignore delayed/out-of-order ticks; never roll an active candle backwards.
                continue
            if candle["start"] != start:
                closed.append((timeframe, candle))
                self.current[timeframe] = {
                    "start": start, "open": price, "high": price,
                    "low": price, "close": price, "ticks": 1,
                }
            else:
                candle["high"] = max(candle["high"], price)
                candle["low"] = min(candle["low"], price)
                candle["close"] = price
                candle["ticks"] += 1
        return closed


class SupabaseSink:
    def __init__(self):
        self.url = required("SUPABASE_URL").rstrip("/")
        self.key = required("SUPABASE_SERVICE_ROLE_KEY")
        self.headers = {
            "apikey": self.key,
            "Authorization": f"Bearer {self.key}",
            "Content-Type": "application/json",
        }

    def rpc(self, name, payload):
        response = requests.post(
            f"{self.url}/rest/v1/rpc/{name}",
            headers=self.headers, json=payload, timeout=15
        )
        if not response.ok:
            detail = (response.text or "")[:500].replace("\\n", " ")
            raise RuntimeError(f"Gain Family database RPC failed HTTP {response.status_code}: {detail}")
        return response

    def status(self, state, tick_at=None, candle_at=None, error=None, bid=None, ask=None):
        payload = {"connection_state": state, "last_error_code": error}
        if tick_at:
            payload["last_tick_at"] = tick_at.isoformat()
        if candle_at:
            payload["last_candle_at"] = candle_at.isoformat()
        if bid is not None and ask is not None:
            payload["last_bid"] = bid
            payload["last_ask"] = ask
            payload["last_mid"] = (float(bid) + float(ask)) / 2
        self.rpc("gain_family_worker_status", {"p_payload": payload})

    def recent_candles(self, limit=600):
        response = self.rpc("gain_family_recent_candles", {"p_limit": limit})
        rows = response.json()
        if not isinstance(rows, list):
            raise RuntimeError("Invalid candle recovery response")
        return rows

    def paper_tick(self, bid, ask, stamp, candidates):
        payload = {
            "bid": bid, "ask": ask, "timestamp": stamp.isoformat(),
            "candidates": candidates,
        }
        return self.rpc("gain_family_paper_tick", {"p_payload": payload}).json()

    def publish_candidate(self, candidate):
        return self.rpc("gain_family_publish_candidate", {"p_candidate": candidate}).json()

    def sync_signals(self):
        return self.rpc("gain_family_sync_signals", {}).json()

    def save_candle(self, timeframe, candle):
        start = datetime.fromtimestamp(candle["start"], timezone.utc)
        end = datetime.fromtimestamp(candle["start"] + TIMEFRAMES[timeframe], timezone.utc)
        payload = {
            "symbol": SYMBOL, "timeframe": timeframe,
            "candle_open": start.isoformat(), "candle_close": end.isoformat(),
            "open_price": candle["open"], "high_price": candle["high"],
            "low_price": candle["low"], "close_price": candle["close"],
            "tick_count": candle["ticks"], "source": "exness_trading_api",
        }
        self.rpc("gain_family_ingest_candle", {"p_candle": payload})

    def verified_members(self):
        response = self.rpc("gain_family_verified_members", {})
        rows = response.json()
        return rows if isinstance(rows, list) else []

    def update_member_balance_band(self, user_id, balance_band, equity_band, checked_at):
        self.rpc("gain_family_update_member_balance", {
            "p_user_id": user_id,
            "p_balance_band": balance_band,
            "p_equity_band": equity_band,
            "p_checked_at": checked_at,
        })


def parse_historical_candles(payload, timeframe, now=None, include_open=False):
    if timeframe not in CHART_TIMEFRAMES:
        raise ValueError("Unsupported timeframe")
    now_epoch = int((now or datetime.now(timezone.utc)).timestamp())
    seconds = CHART_TIMEFRAMES[timeframe]
    rows = payload.get("candles", []) if isinstance(payload, dict) else []
    parsed = []
    for row in rows:
        try:
            stamp = datetime.fromisoformat(str(row["time"]).replace("Z", "+00:00"))
            if stamp.tzinfo is None:
                stamp = stamp.replace(tzinfo=timezone.utc)
            start = int(stamp.timestamp())
            # Indicators only consume fully closed historical bars.
            if not include_open and start + seconds > now_epoch:
                continue
            bid, ask = row["bid"], row["ask"]
            values = {}
            for key in ("open", "high", "low", "close"):
                values[key] = (float(bid[key]) + float(ask[key])) / 2
            if min(values.values()) <= 0:
                continue
            parsed.append({
                "start": start, "open": values["open"], "high": values["high"],
                "low": values["low"], "close": values["close"],
                "ticks": int(float(row.get("volume") or 0)),
            })
        except (KeyError, TypeError, ValueError):
            continue
    return sorted(parsed, key=lambda item: item["start"])


HISTORY_TARGET_CANDLES = 500
HISTORY_PAGE_SIZE = 150


def backfill_missing_history(exness, db, history, history_lock=None):
    # Fetch oldest-to-newest pages. The Exness endpoint may return fewer bars
    # than requested, so continue paging backwards until the target is reached.
    lock = history_lock or threading.RLock()
    for timeframe, seconds in TIMEFRAMES.items():
        try:
            with lock:
                known = {bar.timestamp for bar in history[timeframe]}
            if len(known) >= HISTORY_TARGET_CANDLES:
                continue
            request_limit = getattr(exness, "max_candles_per_request", 0)
            if request_limit < 1:
                log.warning("Skipping %s historical warm-up: Exness candle limit unavailable", timeframe)
                continue
            page_size = min(HISTORY_PAGE_SIZE, request_limit)
            # Use explicit [from,to) windows for deterministic backward paging.
            # Exness defines from as inclusive and to as exclusive; each next page
            # ends exactly at the previous page's oldest candle.
            cursor = int(time.time()) - (int(time.time()) % seconds)
            pages = 0
            consecutive_empty = 0
            while len(known) < HISTORY_TARGET_CANDLES and pages < 12:
                page_start = cursor - page_size * seconds
                payload = exness.candle_history(
                    timeframe, count=page_size, from_epoch=page_start, to_epoch=cursor
                )
                candles = parse_historical_candles(payload, timeframe)
                pages += 1
                if not candles:
                    consecutive_empty += 1
                    if consecutive_empty >= 2:
                        log.warning("%s history pagination stopped after two empty pages", timeframe)
                        break
                    cursor = page_start
                    time.sleep(0.5)
                    continue
                consecutive_empty = 0
                inserted = 0
                with lock:
                    for candle in candles:
                        if candle["start"] in known:
                            continue
                        db.save_candle(timeframe, candle)
                        history[timeframe].append(StrategyCandle(
                            timestamp=candle["start"], open=candle["open"],
                            high=candle["high"], low=candle["low"],
                            close=candle["close"], ticks=candle["ticks"],
                        ))
                        known.add(candle["start"])
                        inserted += 1
                    history[timeframe] = deque(
                        sorted(history[timeframe], key=lambda bar: bar.timestamp)[-600:],
                        maxlen=600,
                    )
                earliest = candles[0]["start"]
                if earliest >= cursor:
                    log.warning("%s history page did not move backward; stopping pagination", timeframe)
                    break
                cursor = earliest
                log.info(
                    "Exness history %s page=%s received=%s inserted=%s total=%s/%s",
                    timeframe, pages, len(candles), inserted, len(known),
                    HISTORY_TARGET_CANDLES,
                )
                # A short page containing only already-known candles is not proof
                # that no older history exists. Continue backwards until the API
                # returns two empty pages or the bounded page budget is exhausted.
                time.sleep(3)
            log.info("Exness historical backfill %s complete: %s/%s candles after %s pages",
                     timeframe, len(known), HISTORY_TARGET_CANDLES, pages)
        except Exception as exc:
            log.exception("Historical candle backfill failed for %s: %s",
                          timeframe, str(exc)[:500])
        # Avoid hammering the Exness REST endpoint between timeframes.
        time.sleep(1)


def start_backfill_background(exness, db, history, history_lock=None):
    """Start slow historical warm-up without blocking the live tick reader."""
    thread = threading.Thread(
        target=backfill_missing_history,
        args=(exness, db, history, history_lock),
        name="gain-family-candle-backfill",
        daemon=True,
    )
    thread.start()
    return thread


def find_tick(message):
    # Exness stream envelopes can include metadata; only accept an explicit XAUUSD quote.
    if not isinstance(message, dict):
        return None
    candidates = [message]
    for key in ("data", "tick", "payload", "result"):
        if isinstance(message.get(key), dict):
            candidates.append(message[key])
    for item in candidates:
        instrument = item.get("instrument") or item.get("symbol")
        if instrument != SYMBOL:
            continue
        bid, ask = item.get("bid"), item.get("ask")
        try:
            bid, ask = float(bid), float(ask)
        except (TypeError, ValueError):
            continue
        if bid <= 0 or ask <= 0 or ask < bid:
            continue
        raw_ts = item.get("timestamp") or item.get("time") or item.get("ts")
        try:
            if isinstance(raw_ts, (int, float)):
                stamp = datetime.fromtimestamp(raw_ts / (1000 if raw_ts > 10**11 else 1), timezone.utc)
            else:
                stamp = datetime.fromisoformat(str(raw_ts).replace("Z", "+00:00"))
                if stamp.tzinfo is None:
                    stamp = stamp.replace(tzinfo=timezone.utc)
        except Exception:
            stamp = datetime.now(timezone.utc)
        return bid, ask, stamp
    return None



class ExnessPartnershipClient:
    """Read-only Partnership API client. Credentials never leave this worker."""
    def __init__(self):
        self.api_key = required("EXN_PARTNERSHIP_API_KEY")
        self.key = load_signing_key(required("EXN_PARTNERSHIP_PRIVATE_KEY"))
        raw_host = required("EXN_PARTNERSHIP_API_HOST").strip()
        if "://" not in raw_host:
            raw_host = "https://" + raw_host
        self.host = https_origin(raw_host)

    def _headers(self, method, path, body=b""):
        timestamp = int(time.time() * 1000)
        payload = json.dumps({
            "api_key": self.api_key,
            "idempotency_key": "",
            "timestamp": timestamp,
            "sign_version": 1,
            "method": method.upper(),
            "path": path,
            "body_hash": b64url(hashlib.sha256(body).digest()),
        }, separators=(",", ":"), ensure_ascii=False).encode()
        return {
            "Accept": "application/json",
            "Content-Type": "application/json",
            "User-Agent": "GainFamilySignals/1.0",
            "EXN-API-KEY": self.api_key,
            "EXN-IDEMPOTENCY-KEY": "",
            "EXN-TIMESTAMP": str(timestamp),
            "EXN-SIGN-VERSION": "1",
            "EXN-DATA": b64url(payload),
            "EXN-SIGN": b64url(self.key.sign(payload)),
        }

    def request(self, method, path, body=None):
        raw = b"" if body is None else json.dumps(
            body, separators=(",", ":"), ensure_ascii=False
        ).encode()
        for attempt in range(2):
            response = requests.request(
                method.upper(), self.host + path, data=raw,
                headers=self._headers(method, path, raw), timeout=10,
                allow_redirects=False,
            )
            if response.ok:
                return response.json()
            if response.status_code not in (429, 500, 502, 503, 504) or attempt == 1:
                # Do not include request payloads, credentials, or customer email in logs/errors.
                raise RuntimeError(f"Exness Partnership API returned HTTP {response.status_code}")
            try:
                delay = float(response.headers.get("Retry-After", ""))
            except (TypeError, ValueError):
                delay = min(2 ** attempt, 3)
            time.sleep(max(1.0, min(delay, 4.0)))
        raise RuntimeError("Exness Partnership API retries exhausted")

    def self_test(self):
        # Confirm both partner identity access and the client-report read scope.
        link = self.request("GET", "/v1/partnership/partner/default-link")
        report = self.request("GET", "/v1/partnership/reports/clients?limit=1&offset=0")
        filter_query = urlencode([
            ("short_client_uid", "00000000"),
            ("short_client_uid", "00000001"),
            ("limit", "1"),
            ("offset", "0"),
        ])
        filtered = self.request("GET", "/v1/partnership/reports/clients?" + filter_query)
        if (not isinstance(link, dict) or not isinstance(report, dict)
                or not isinstance(report.get("data"), list)
                or not isinstance(filtered, dict)
                or not isinstance(filtered.get("data"), list)):
            raise RuntimeError("Partnership API returned an unexpected response")
        return {"partner_link": True, "client_report": True, "client_uid_filter": True}

    def verify_email(self, email):
        affiliation = self.request(
            "POST", "/v1/partnership/affiliation", {"email": email}
        )
        if not isinstance(affiliation, dict) or affiliation.get("affiliation") is not True:
            return {"affiliated": False, "balance_band": None, "equity_band": None,
                    "account_id": None, "client_uid": None, "report_checked_at": None}
        short_uid = affiliation.get("client_uid")
        if not isinstance(short_uid, str) or not short_uid.strip():
            return {"affiliated": True, "report_pending": True,
                    "balance_band": None, "equity_band": None,
                    "account_id": (affiliation.get("accounts") or [None])[0],
                    "client_uid": None, "report_checked_at": None}
        query = urlencode([
            ("short_client_uid", short_uid.strip()),
            ("limit", "1000"),
            ("offset", "0"),
        ])
        report = self.request("GET", "/v1/partnership/reports/clients?" + query)
        rows = report.get("data", []) if isinstance(report, dict) else []
        row = next((item for item in rows if isinstance(item, dict)), None)
        if row is None:
            return {"affiliated": True, "report_pending": True,
                    "balance_band": None, "equity_band": None,
                    "account_id": (affiliation.get("accounts") or [None])[0],
                    "client_uid": short_uid, "report_checked_at": datetime.now(timezone.utc).isoformat()}
        accounts = affiliation.get("accounts") or []
        raw_balance_band = row.get("client_balance")
        raw_equity_band = row.get("client_equity")
        try:
            balance_band = int(raw_balance_band) if str(raw_balance_band).isdigit() else None
        except (TypeError, ValueError):
            balance_band = None
        try:
            equity_band = int(raw_equity_band) if str(raw_equity_band).isdigit() else None
        except (TypeError, ValueError):
            equity_band = None
        return {
            "affiliated": True,
            "report_pending": balance_band is None,
            "balance_band": balance_band,
            "equity_band": equity_band,
            "account_id": str(accounts[0]) if accounts else None,
            "client_uid": short_uid,
            "client_status": row.get("client_status"),
            "kyc_passed": row.get("kyc_passed"),
            "ftd_received": row.get("ftd_received"),
            "ftt_made": row.get("ftt_made"),
            "report_checked_at": datetime.now(timezone.utc).isoformat(),
        }

    def clients_report_for_short_uids(self, short_uids):
        params = [("short_client_uid", uid) for uid in short_uids]
        params.extend([("limit", "1000"), ("offset", "0")])
        report = self.request("GET", "/v1/partnership/reports/clients?" + urlencode(params))
        return report.get("data", []) if isinstance(report, dict) else []


def refresh_member_verifications(db, partnership):
    members = db.verified_members()
    short_uids = sorted({
        str(row.get("exness_client_uid", "")).strip()
        for row in members if row.get("exness_client_uid")
    })
    if not short_uids:
        return 0
    updated = 0
    checked_at = datetime.now(timezone.utc).isoformat()
    # Exness accepts array filters; keep each request bounded and far below
    # the partner-wide 600 requests/minute limit.
    for offset in range(0, len(short_uids), 50):
        batch = short_uids[offset:offset + 50]
        rows = partnership.clients_report_for_short_uids(batch)
        by_uid = {
            str(row.get("client_uid", ""))[:8]: row
            for row in rows if isinstance(row, dict) and row.get("client_uid")
        }
        for member in members:
            uid = str(member.get("exness_client_uid", "")).strip()
            if uid not in batch or uid not in by_uid:
                continue
            row = by_uid[uid]
            try:
                band = int(row.get("client_balance"))
            except (TypeError, ValueError):
                band = None
            try:
                equity = int(row.get("client_equity"))
            except (TypeError, ValueError):
                equity = None
            if band not in (1, 2, 3, 4, 5, 6):
                band = None
            if equity not in (1, 2, 3, 4, 5, 6):
                equity = None
            db.update_member_balance_band(member["user_id"], band, equity, checked_at)
            updated += 1
        time.sleep(0.25)
    return updated


def start_partnership_refresh_background(db, partnership):
    def refresh_loop():
        while True:
            # Allow the worker and HTTP listener to finish startup first.
            time.sleep(60)
            try:
                updated = refresh_member_verifications(db, partnership)
                if updated:
                    log.info("Automatic Exness member balance refresh updated %s members", updated)
            except Exception as exc:
                log.warning("Automatic Exness member balance refresh failed: %s", type(exc).__name__)
            time.sleep(6 * 60 * 60)

    thread = threading.Thread(
        target=refresh_loop, name="gain-family-partnership-refresh", daemon=True
    )
    thread.start()
    return thread


def start_partnership_http_server(partnership=None):
    # Use the service-role key only as the Supabase Auth API key. The caller
    # presents its own Supabase access token; never compare a rotated service
    # key copied between Edge Functions and Railway as a shared bearer secret.
    supabase_url = https_origin(required("SUPABASE_URL"))
    supabase_service_key = required("SUPABASE_SERVICE_ROLE_KEY")
    partnership = partnership or ExnessPartnershipClient()
    market_data = ExnessReadOnly()
    market_data.connect()

    def authenticated_user(authorization):
        match = re.fullmatch(r"Bearer\s+(.+)", authorization or "", re.IGNORECASE)
        if not match:
            return None
        response = requests.get(
            supabase_url + "/auth/v1/user",
            headers={
                "apikey": supabase_service_key,
                "Authorization": "Bearer " + match.group(1).strip(),
            },
            timeout=10,
            allow_redirects=False,
        )
        if response.status_code != 200:
            return None
        try:
            user = response.json()
        except ValueError:
            return None
        return user if isinstance(user, dict) and user.get("id") else None

    class Handler(BaseHTTPRequestHandler):
        def _send(self, status, payload):
            raw = json.dumps(payload, separators=(",", ":")).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def do_GET(self):
            if self.path == "/health":
                self._send(200, {"ok": True, "service": "gain-family-worker"})
            elif self.path == "/partnership/health":
                if authenticated_user(self.headers.get("Authorization", "")) is None:
                    self._send(401, {"error": "unauthorized"})
                    return
                try:
                    partnership.self_test()
                    self._send(200, {"ok": True, "partnership_api": "connected"})
                except Exception as exc:
                    log.error("Partnership API self-test failed: %s", type(exc).__name__)
                    self._send(503, {"ok": False, "partnership_api": "unavailable"})
            elif urlsplit(self.path).path == "/market/candles":
                if authenticated_user(self.headers.get("Authorization", "")) is None:
                    self._send(401, {"error": "unauthorized"})
                    return
                try:
                    query = dict(item.split("=", 1) for item in urlsplit(self.path).query.split("&") if "=" in item)
                    timeframe = query.get("timeframe", "M15").upper()
                    if timeframe not in CHART_TIMEFRAMES:
                        self._send(400, {"error": "unsupported_timeframe"})
                        return
                    try:
                        limit = max(50, min(int(query.get("limit", "300")), 500))
                    except ValueError:
                        self._send(400, {"error": "invalid_limit"})
                        return
                    payload = partnership  # keep Partnership API credentials isolated from market data
                    candles_payload = market_data.candle_history(timeframe, count=limit)
                    candles = parse_historical_candles(candles_payload, timeframe, include_open=True)
                    self._send(200, {
                        "symbol": SYMBOL,
                        "timeframe": timeframe,
                        "source": "Exness Trading API",
                        "updated_at": datetime.now(timezone.utc).isoformat(),
                        "candles": candles[-limit:],
                    })
                except Exception as exc:
                    log.error("Chart candle request failed: %s", type(exc).__name__)
                    self._send(502, {"error": "market_data_unavailable"})
            else:
                self._send(404, {"error": "not_found"})

        def do_POST(self):
            if self.path != "/partnership/verify":
                self._send(404, {"error": "not_found"})
                return
            if authenticated_user(self.headers.get("Authorization", "")) is None:
                self._send(401, {"error": "unauthorized"})
                return
            try:
                size = int(self.headers.get("Content-Length", "0"))
                if size < 2 or size > 4096:
                    self._send(400, {"error": "invalid_request"})
                    return
                body = json.loads(self.rfile.read(size))
                email = str(body.get("email", "")).strip().lower()
                if len(email) > 254 or not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", email):
                    self._send(400, {"error": "invalid_email"})
                    return
                result = partnership.verify_email(email)
                self._send(200, result)
            except RuntimeError as exc:
                log.error("Partnership verification request failed: %s", str(exc)[:100])
                self._send(502, {"error": "partnership_unavailable"})
            except Exception as exc:
                log.error("Partnership verification failed: %s", type(exc).__name__)
                self._send(500, {"error": "verification_failed"})

        def log_message(self, fmt, *args):
            # Suppress request lines to avoid accidentally logging submitted email addresses.
            return

    port = int(os.getenv("PORT", "8080"))
    server = ThreadingHTTPServer(("0.0.0.0", port), Handler)
    thread = threading.Thread(target=server.serve_forever, name="gain-family-http", daemon=True)
    thread.start()
    log.info("Gain Family internal verification HTTP service listening on port %s", port)
    return server



def run():
    exness = ExnessReadOnly()
    db = SupabaseSink()
    partnership = ExnessPartnershipClient()
    partnership_http = start_partnership_http_server(partnership)
    partnership_refresh_thread = start_partnership_refresh_background(db, partnership)
    aggregator = CandleAggregator()
    # Rolling, in-memory closed-bar history. Restarting the worker resets warm-up;
    # no candidate can be published from incomplete history.
    history = defaultdict(lambda: deque(maxlen=600))
    try:
        recovered = db.recent_candles(600)
        for row in recovered:
            timeframe = row["timeframe"]
            start = datetime.fromisoformat(row["candle_open"].replace("Z", "+00:00"))
            history[timeframe].append(StrategyCandle(
                timestamp=int(start.timestamp()),
                open=float(row["open_price"]), high=float(row["high_price"]),
                low=float(row["low_price"]), close=float(row["close_price"]),
                ticks=int(row.get("tick_count") or 0),
            ))
        for timeframe in TIMEFRAMES:
            history[timeframe] = deque(sorted(history[timeframe], key=lambda x: x.timestamp)[-600:], maxlen=600)
        log.info("Recovered closed candle history from database: %s", {k: len(v) for k, v in history.items()})
    except Exception as exc:
        log.error("Candle history recovery failed: %s", type(exc).__name__)
        raise
    history_lock = threading.RLock()
    backfill_thread = None
    while True:
        ws = None
        try:
            # Establish the live stream before slow historical warm-up requests.
            # A stalled candle endpoint must never hold up incoming XAUUSD ticks.
            exness.connect()
            path = f"/v1/server-events/accounts/{exness.account_id}/ws/ticks"
            ws_url = exness.access_point.replace("https://", "wss://") + path
            db.status("connecting")
            headers = exness.websocket_headers(path)
            ws = websocket.create_connection(
                ws_url, header=headers, timeout=30, enable_multithread=True
            )
            ws.send(json.dumps({
                "id": "gain-family-xauusd-live",
                "subscribe": {
                    "event": "ticks",
                    "instruments": [SYMBOL],
                    "send-last-ticks-on-subscribe": True,
                },
            }))
            db.status("connected")
            last_status_tick = 0.0
            log.info("Subscribed to Exness live tick stream for %s", SYMBOL)
            if backfill_thread is None or not backfill_thread.is_alive():
                backfill_thread = start_backfill_background(exness, db, history, history_lock)
                log.info("Historical candle backfill started in background; live ticks remain unblocked")
            while True:
                try:
                    raw = ws.recv()
                except websocket.WebSocketTimeoutException:
                    # A quiet market is not a broken socket; keep the stream open.
                    continue
                if not raw:
                    continue
                try:
                    message = json.loads(raw)
                except json.JSONDecodeError:
                    continue
                tick = find_tick(message)
                if tick is None:
                    continue
                bid, ask, stamp = tick
                price = (bid + ask) / 2
                closed = aggregator.add(price, stamp)
                if stamp.timestamp() - last_status_tick >= 10:
                    db.status("connected", tick_at=stamp, bid=bid, ask=ask)
                    last_status_tick = stamp.timestamp()
                new_candidates = []
                for timeframe, candle in closed:
                    db.save_candle(timeframe, candle)
                    db.status("connected", candle_at=stamp)
                    bar = StrategyCandle(
                        timestamp=int(candle["start"]),
                        open=float(candle["open"]), high=float(candle["high"]),
                        low=float(candle["low"]), close=float(candle["close"]),
                        ticks=int(candle["ticks"]),
                    )
                    with history_lock:
                        history[timeframe].append(bar)
                        timeframe_history = list(history[timeframe])
                        h1_history = list(history["H1"])
                        h4_history = list(history["H4"])
                    log.info("Saved closed %s candle for %s", timeframe, SYMBOL)

                    # Conservative MTF filter: M15 requires H1 + H4 agreement;
                    # H1 requires H4 agreement; H4 is evaluated independently.
                    if timeframe == "M15":
                        higher = [trend_of(h1_history), trend_of(h4_history)]
                        if None in higher or higher[0] != higher[1]:
                            continue
                        higher_trend = higher[0]
                    elif timeframe == "H1":
                        higher_trend = trend_of(h4_history)
                        if higher_trend not in ("BUY", "SELL"):
                            continue
                    else:
                        higher_trend = None

                    candidates = evaluate_bbma_all(timeframe, timeframe_history, higher_trend)
                    for candidate in candidates:
                        log.info(
                            "BBMA FORWARD TEST CANDIDATE %s %s status=%s entry=%s sl=%s tp=%s setup=%s",
                            timeframe, candidate["direction"], candidate["status"],
                            candidate.get("entry"), candidate.get("stop_loss"),
                            candidate.get("take_profits"), candidate["setup"],
                        )
                        new_candidates.append(candidate)
                        if candidate.get("status") == "RESEARCH_CANDIDATE":
                            published = db.publish_candidate(candidate)
                            if published.get("published"):
                                log.info("LIVE EKSPERIMENTAL SIGNAL PUBLISHED id=%s %s %s %s",
                                         published.get("signal_id"), timeframe,
                                         candidate["direction"], candidate["setup"])
                # The tick that closes the signal candle is the first quote of the
                # next bar. Simulated entries use ask for BUY and bid for SELL.
                paper_result = db.paper_tick(
                    bid=bid, ask=ask, stamp=stamp,
                    candidates=new_candidates,
                )
                if paper_result.get("opened") or paper_result.get("updated"):
                    log.info("Paper forward-test ledger: %s", paper_result)
                sync_result = db.sync_signals()
                if sync_result.get("updated"):
                    log.info("Member signal statuses synchronized: %s", sync_result)
        except KeyboardInterrupt:
            raise
        except Exception as exc:
            # Never log request headers, API key, or private signing material.
            log.error("Worker reconnecting after %s: %s", type(exc).__name__, str(exc)[:200])
            try:
                db.status("error", error=type(exc).__name__)
            except Exception:
                pass
            time.sleep(5)
        finally:
            if ws is not None:
                try:
                    ws.close()
                except Exception:
                    pass


if __name__ == "__main__":
    run()
