"""Ed25519 signature for forecast.json, checked by the app.

    python -m flood_ml.sign keygen --key-id fr-2026-1
    FORECAST_SIGNING_KEY=... FORECAST_KEY_ID=fr-2026-1 python -m flood_ml.sign sign output/forecast.json
"""
import argparse
import base64
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

PREFIX = b"FloodReady forecast.json v1\n"
CARD_PREFIX = b"FloodReady warning card v1\n"


def _private_key(seed_b64):
    seed = base64.b64decode(seed_b64, validate=True)
    if len(seed) != 32:
        raise ValueError("The signing key must be 32 bytes (base64)")
    return Ed25519PrivateKey.from_private_bytes(seed)


def public_key_b64(seed_b64):
    pub = _private_key(seed_b64).public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
    return base64.b64encode(pub).decode()


def sign_bytes(data, seed_b64):
    """The app reads forecast.json as text, so the file must be plain ASCII."""
    data.decode("ascii")
    return base64.b64encode(_private_key(seed_b64).sign(PREFIX + data)).decode()


def verify_bytes(data, signature_b64, public_b64):
    pub = Ed25519PublicKey.from_public_bytes(base64.b64decode(public_b64))
    try:
        pub.verify(base64.b64decode(signature_b64), PREFIX + data)
        return True
    except Exception:
        return False


def _b64url(data):
    return base64.urlsafe_b64encode(data).decode().rstrip("=")


def add_warning_cards(forecast, stations, seed_b64, key_id):
    """Signs one small card per station at Alert or above, now or in 3 hours. Phones share it as a QR code."""
    if forecast["is_practice_data"]:
        return 0
    key, by_id, n = _private_key(seed_b64), {s["id"]: s for s in stations}, 0
    for e in forecast["stations"]:
        st = by_id[e["station_id"]]
        now, later = (sum(e[k] >= st[lv] for lv in ("alert", "warning", "danger"))
                      for k in ("current_level_m", "predicted_level_m"))
        if max(now, later) == 0:
            continue
        measured = datetime.strptime(e["based_on"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
        body = json.dumps({"k": key_id, "s": st["id"], "n": st["name"], "t": int(measured.timestamp()),
                           "m": round(e["current_level_m"], 2), "r": now,
                           "p": round(e["predicted_level_m"], 2), "f": later}, separators=(",", ":")).encode("ascii")
        e["card"] = f"{_b64url(body)}.{_b64url(key.sign(CARD_PREFIX + body))}"
        n += 1
    return n


def sign_file(path, seed_b64, key_id):
    path = Path(path)
    sig = {"alg": "Ed25519", "key_id": key_id, "signature": sign_bytes(path.read_bytes(), seed_b64)}
    out = path.with_name(path.name + ".sig")
    out.write_bytes((json.dumps(sig) + "\n").encode("ascii"))
    return out


def keygen():
    seed = Ed25519PrivateKey.generate().private_bytes_raw()
    seed_b64 = base64.b64encode(seed).decode()
    return seed_b64, public_key_b64(seed_b64)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd")
    k = sub.add_parser("keygen", help="make a new signing key")
    k.add_argument("--key-id", default="fr-1")
    s = sub.add_parser("sign", help="sign forecast.json")
    s.add_argument("file")
    a = p.parse_args(argv)
    if a.cmd == "keygen":
        seed, pub = keygen()
        print("PRIVATE (GitHub secret FORECAST_SIGNING_KEY; never commit it):")
        print(f"  {seed}")
        print(f"PUBLIC (add to trustedForecastKeys in forecast_signature.dart):")
        print(f"  '{a.key_id}': '{pub}',")
        return 0
    if a.cmd == "sign":
        seed, key_id = os.environ.get("FORECAST_SIGNING_KEY"), os.environ.get("FORECAST_KEY_ID")
        if not seed or not key_id:
            raise SystemExit("Set FORECAST_SIGNING_KEY and FORECAST_KEY_ID")
        print(f"Signed: {sign_file(a.file, seed, key_id)}")
        return 0
    p.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main())
