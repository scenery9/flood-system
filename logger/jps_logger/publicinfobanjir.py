"""National JPS pages: a second source for Selangor and Melaka, the only one for the training states.
Positions come from the JPS map feed, matched by each row's graph link. Bad rows are skipped, never guessed."""
import json
import math
from html.parser import HTMLParser

from . import jps

BASE = "https://publicinfobanjir.water.gov.my"
STATE_CODES = {"Selangor": "SEL", "Melaka": "MLK", "Kelantan": "KEL", "Terengganu": "TRG", "Pahang": "PHG",
               "Johor": "JHR"}
MAP_FEED_URL = f"{BASE}/wp-content/themes/enlighten/data/latestreadingstrendabc.json"


def river_url(state):
    return (f"{BASE}/index.php/aras-air/data-paras-air/aras-air-data/"
            f"?state={STATE_CODES[state]}&district=ALL&station=ALL&lang=en")


def rain_url(state):
    return (f"{BASE}/wp-content/themes/shapely/agency/searchresultrainfall.php"
            f"?state={STATE_CODES[state]}&district=ALL&station=ALL&language=1&loginStatus=0")


class _Cells(list):
    link = None  # station id in the row's graph link, the same id the map feed uses


class _Rows(HTMLParser):
    """Rows start at <tr> or the first <td> after a row ended, because the HTML is loose."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.rows, self._row, self._cell, self._th = [], None, None, False

    def handle_starttag(self, tag, attrs):
        if tag == "tr":
            self._close_row()
            self._row, self._th = _Cells(), False
        elif tag in ("td", "th"):
            if self._row is None:
                self._row, self._th = _Cells(), False
            self._close_cell()
            self._th = self._th or tag == "th"
            self._cell = {"text": [], "label": (dict(attrs).get("data-th") or "").strip().lower() or None}
        elif tag == "a" and self._row is not None and self._row.link is None:
            href = dict(attrs).get("href") or ""
            if "stationid=" in href:
                self._row.link = href.split("stationid=", 1)[1].split("&", 1)[0].strip() or None
        elif tag == "br" and self._cell is not None:
            self._cell["text"].append(" ")

    def handle_endtag(self, tag):
        if tag in ("td", "th"):
            self._close_cell()
        elif tag in ("tr", "table", "tbody"):
            self._close_row()

    def handle_data(self, data):
        if self._cell is not None:
            self._cell["text"].append(data)

    def _close_cell(self):
        if self._cell is not None and self._row is not None:
            self._row.append((" ".join("".join(self._cell["text"]).split()), self._cell["label"]))
        self._cell = None

    def _close_row(self):
        self._close_cell()
        if self._row and not self._th:
            self.rows.append(self._row)
        self._row, self._th = None, False


def _rows(html):
    p = _Rows()
    p.feed(html or "")
    p.close()
    p._close_row()
    return p.rows


def _name(text):
    """Drops the equipment tag, e.g. ' (F2)'."""
    t = " ".join((text or "").split())
    if t.endswith(")") and "(" in t:
        head, tag = t.rsplit("(", 1)
        if len(tag) <= 6 and tag[:-1].replace(" ", "").isalnum() and tag[:-1].upper() == tag[:-1]:
            t = head.strip()
    return t


def _district(text):
    t = " ".join((text or "").split()).upper()
    return t or None


def _time_ok(text):
    return jps.parse_time(text) is not None


def river_stations(html):
    """Columns are found by their data-th label, so a moved column is not misread."""
    out = []
    for cells in _rows(html):
        by = {label: text for text, label in cells if label}
        code, name, at = by.get("station id", "").strip(), by.get("station name", "").strip(), by.get("last update", "")
        if not code or not name or not _time_ok(at) or "wl" not in by:
            continue
        out.append({
            "code": code, "name": _name(name), "district": _district(by.get("district")),
            "basin": (by.get("main basin (mm)") or "").strip() or None, "lat": None, "lon": None, "map_id": cells.link,
            "time": at, "level": jps._number(by.get("wl")), "normal": jps._number(by.get("normal")),
            "alert": jps._number(by.get("alert")), "warning": jps._number(by.get("warning")),
            "danger": jps._number(by.get("danger")),
        })
    return out


def rain_stations(html):
    out = []
    for cells in _rows(html):
        if len(cells) < 8:
            continue
        code, name, at = cells[1][0].strip(), cells[2][0].strip(), cells[4][0]
        if not code or not name or not _time_ok(at):
            continue
        out.append({
            "code": code, "name": _name(name), "district": _district(cells[3][0]),
            "lat": None, "lon": None, "map_id": cells.link, "time": at,
            "today": jps._number(cells[-2][0]), "hourly": jps._number(cells[-1][0]),
        })
    return out


def _coord(v, low, high):
    try:
        x = float(v)
    except (TypeError, ValueError):
        return None
    return x if math.isfinite(x) and low <= x <= high else None


def map_positions(text):
    """Map feed id -> (lat, lon). Positions outside Malaysia are dropped."""
    out = {}
    for r in json.loads(text or "[]"):
        lat, lon = _coord(r.get("c"), 0.5, 7.5), _coord(r.get("d"), 99.0, 120.0)
        if r.get("a") and lat is not None and lon is not None:
            out[str(r["a"]).strip()] = (lat, lon)
    return out


def add_positions(rows, positions):
    for r in rows:
        r["lat"], r["lon"] = positions.get(r.get("map_id"), (None, None))
    return rows
