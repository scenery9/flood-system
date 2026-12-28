"""TP101 signer matches the Node-made fixtures that the Dart verifier is tested with."""
import base64
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from flood_ml.sign import add_warning_cards, keygen, public_key_b64, sign_bytes, sign_file, verify_bytes  # noqa: E402

FIX = ROOT.parent / "packages" / "flood_core" / "test" / "fixtures" / "signed"
KEYS = json.loads((FIX / "keys.json").read_text())
BODY = (FIX / "forecast.json").read_bytes()
SIG = json.loads((FIX / "forecast.json.sig").read_text())


def test_same_signature_as_the_app_fixture():
    # Ed25519 is deterministic
    assert public_key_b64(KEYS["test_seed"]) == KEYS["test_public_key"]
    assert sign_bytes(BODY, KEYS["test_seed"]) == SIG["signature"]


def test_sign_file_writes_the_sig_file_the_app_reads(tmp_path):
    f = tmp_path / "forecast.json"
    f.write_bytes(BODY)
    out = sign_file(f, KEYS["test_seed"], "test-2026-1")
    assert out.name == "forecast.json.sig"
    assert json.loads(out.read_text()) == {"alg": "Ed25519", "key_id": "test-2026-1", "signature": SIG["signature"]}


def test_changed_bytes_and_other_keys_do_not_verify():
    assert verify_bytes(BODY, SIG["signature"], KEYS["test_public_key"])
    assert not verify_bytes(BODY + b" ", SIG["signature"], KEYS["test_public_key"])
    assert not verify_bytes(BODY, SIG["signature"], KEYS["attacker_public_key"])
    assert not verify_bytes(BODY, KEYS["signature_without_prefix"], KEYS["test_public_key"])


def test_new_keys_are_random_and_work():
    (s1, p1), (s2, p2) = keygen(), keygen()
    assert s1 != s2 and p1 != p2
    assert len(base64.b64decode(s1)) == 32 and len(base64.b64decode(p1)) == 32
    assert verify_bytes(b"{}", sign_bytes(b"{}", s1), p1)


def test_refuses_non_ascii_and_bad_keys():
    with pytest.raises(UnicodeDecodeError):
        sign_bytes("{\"name\": \"Sg. Klang \u00e9\"}".encode(), KEYS["test_seed"])
    with pytest.raises(ValueError):
        sign_bytes(b"{}", base64.b64encode(b"short").decode())


STATION = {"id": "BKLG0002L", "name": "TAMAN SRI MUDA", "normal": 2.8, "alert": 4.4, "warning": 4.7, "danger": 5.0}


def _forecast(now, later, practice=False):
    return {"is_practice_data": practice, "stations": [{"station_id": "BKLG0002L", "based_on": "2026-12-28T02:00:00Z",
                                                        "current_level_m": now, "predicted_level_m": later}]}


def test_warning_card_matches_the_app_fixture():
    f = _forecast(4.512, 5.031)
    assert add_warning_cards(f, [STATION], KEYS["test_seed"], "test-2026-1") == 1
    assert f["stations"][0]["card"] == (FIX / "warning_card.txt").read_text().strip()
    assert len(f["stations"][0]["card"]) < 300  # still an easy QR code to scan


def test_no_card_below_alert_or_for_practice_data():
    for f in (_forecast(3.0, 4.39), _forecast(4.5, 5.0, practice=True)):
        assert add_warning_cards(f, [STATION], KEYS["test_seed"], "test-2026-1") == 0
        assert "card" not in f["stations"][0]
