from datetime import datetime, timezone

import requests

from jps_logger import jkm_floods

POINT = {"id": "7", "name": "SK  Meru", "daerah": "Kuantan", "mukim": "Beserah", "latti": "3.80", "longi": "103.30",
         "bencana": "Banjir", "mangsa": "40", "keluarga": "x"}


def test_keeps_open_flood_centres_with_a_position():
    row = jkm_floods.clean(POINT, "Pahang", "2026-12-29T00:00:00Z")
    assert (row["centre_id"], row["name"], row["district"], row["people"], row["families"]) == (7, "SK Meru", "KUANTAN", 40, None)
    for bad in ({"bencana": "Ribut"}, {"latti": ""}, {"longi": "0"}, {"id": None}):
        assert jkm_floods.clean({**POINT, **bad}, "Pahang", "t") is None


def test_one_state_that_fails_does_not_stop_the_others():
    class Reply:
        content = b"x"
        def raise_for_status(self): pass
        def json(self): return {"points": [POINT]}

    class Empty(Reply):
        content = b""

    def get(url, params):
        if params["a"] == 3:
            raise requests.ConnectionError
        return Reply() if params["a"] == 6 else Empty()
    rows, failed = jkm_floods.fetch(datetime(2026, 12, 29, tzinfo=timezone.utc), get, lambda _: None)
    assert [r["state"] for r in rows] == ["Pahang"] and failed == ["Kelantan"]
