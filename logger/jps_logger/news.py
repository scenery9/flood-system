"""Finds news reports near a river that reached Danger. A person must confirm each match.

    python -m jps_logger.news --since 2026-11-17 --until 2026-12-26
    python -m jps_logger.news --training --since 2026-12-25 --until 2026-12-31   (Kelantan, Terengganu, Pahang, Johor)
    python -m jps_logger.news --live   (newest Selangor and Melaka news for the app, not confirmed)
"""
import argparse
import html
import json
import re
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

import pandas as pd
import requests

from .archive import DATA_DIR, TRAINING_DIR, read_archive
from .collect import TRAINING_STATES
from .jkr import MYT, distance_km
from .stations_file import thresholds_ok

# Sites whose robots.txt allows this (checked 29 Dec 2026). NST and Bernama bar AI tools, so search them by hand
SEARCH_SITES = ["www.kosmo.com.my", "berita.rtm.gov.my", "malaysiagazette.com", "melakahariini.my",
                "www.therakyatpost.com", "thesun.my", "www.scoop.my"]
# Public article lists. {ym} is the year and month
LIST_SITES = {
    "astroawani.com": ["https://www.astroawani.com/sitemap/article-{ym}.xml"],
    "malaysiakini.com": ["https://www.malaysiakini.com/en/sitemap_index.xml",
                         "https://www.malaysiakini.com/my/sitemap_index.xml"],
    "getaran.my": ["https://www.getaran.my/sitemap.xml"],
    "mediaselangor.com": ["https://mediaselangor.com/ms/tag/banjir", "https://mediaselangor.com/en/tag/floods"],
}
LINK_WORDS = re.compile(r"banjir|flood|naik-air|dinaiki-air", re.I)
APP_STATES = ("Selangor", "Melaka")
OTHER_STATES = ("kelantan", "terengganu", "pahang", "johor", "kedah", "perak", "perlis", "penang", "pinang", "sabah", "sarawak")
MONTHS = {"nov": 11, "dis": 12, "dec": 12, "jan": 1, "feb": 2}
DAY = re.compile(r"\b(\d{1,2})\s+(Nov|Dis|Dec|Jan|Feb)[a-z]*\b(?!\s+20(?!26|27))|\b(Nov|Dec|Jan|Feb)[a-z]*\.?\s+(\d{1,2})\b"
                 r"(?!,?\s+20(?!26|27))")
HEADERS = {"User-Agent": "student-flood-research (reads public news search)"}
OVERPASS = "https://overpass-api.de/api/interpreter"
PLACE_KINDS = '[place~"^(town|village|suburb|neighbourhood|hamlet|quarter)$"][name]'
APP_BOX = [(2.0, 100.75, 3.90, 102.65)]
TRAINING_BOX = [(1.2, 102.4, 2.9, 104.6), (2.4, 101.3, 4.8, 103.7), (3.9, 102.3, 5.9, 103.6), (4.5, 101.3, 6.3, 102.7)]
NEWS_DIR = DATA_DIR / "incidents" / "news"
STATIONS = DATA_DIR.parent / "ml" / "stations_training.json"
FLOOD = re.compile(r"banjir|flood|dinaiki air|ditenggelami|dilimpahi|\bbah\b", re.I)
NEAR_TEXT = 600      # letters between the place and a flood word
MAX_KM = 5.0
LIVE_DAYS, KEEP_NEWS_DAYS = 2, 14
SENTENCE_END = re.compile(r"(?<!\bKg)(?<!\bSg)(?<!\bBt)(?<!\bDr)(?<!\bJln)(?<!\bTmn)[.!?]\s+")
# Forecasts, projects and old floods are not a flood now
NOT_A_FLOOD_NOW = re.compile(r"ramal|dijangka|berisiko|berpotensi|mitigasi|projek|tebatan|forecast|expected|at risk|mitigation|project|"
                             r"tahun lalu|last year|pada 20\d\d|in 20\d\d", re.I)
CASE_GAP = pd.Timedelta(hours=24)
BEFORE, AFTER = pd.Timedelta(hours=12), pd.Timedelta(hours=48)
KEYS = ["station_code", "danger_at", "place", "url"]
COLUMNS = ["station_code", "station_name", "district", "danger_at", "place", "distance_km", "published_at", "title",
           "url", "confirmed", "note"]


def danger_cases(levels, stations, level="danger"):
    """First reading at Danger (or `level`) after at least 24 hours below it. Far-off sensor values are dropped."""
    s = {x["id"]: x for x in stations}
    df = levels[levels["station_code"].isin(s)].copy()
    danger, normal = (df["station_code"].map({k: v[c] for k, v in s.items()}) for c in (level, "normal"))
    df = df[(df["level_m"] >= danger) & (df["level_m"] < danger + 4) & (df["level_m"] > normal - 15)]
    df["at"] = pd.to_datetime(df["observed_at"], utc=True)
    df = df.sort_values(["station_code", "at"])
    gap = df.groupby("station_code")["at"].diff()
    return df[gap.isna() | (gap > CASE_GAP)][["station_code", "at"]].reset_index(drop=True)


def read_levels(data, since, until):
    days = [p for p in sorted(Path(data).glob("20*/*/*.csv.gz")) if since <= p.name[:10] <= until]
    df = pd.concat([pd.read_csv(p, dtype={"station_code": str}) for p in days])
    return df[df["kind"] == "level"]


def clean_text(s):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", s))).strip()


def fetch_articles(site, since, until, session=requests, pause_s=1.0):
    out = {}
    for word in ("banjir", "flood"):
        page, pages = 1, 1
        while page <= pages:
            r = session.get(f"https://{site}/wp-json/wp/v2/posts", headers=HEADERS, timeout=40, params={
                "search": word, "after": f"{since}T00:00:00", "before": f"{until}T23:59:59", "per_page": 100,
                "page": page, "_fields": "date,link,title,content"})
            r.raise_for_status()
            pages = int(r.headers.get("X-WP-TotalPages") or 1)
            for a in r.json():
                out[a["link"]] = {"url": a["link"], "at": pd.Timestamp(a["date"], tz=MYT),
                                  "title": clean_text(a["title"]["rendered"]),
                                  "text": clean_text(a["title"]["rendered"] + ". " + a["content"]["rendered"])}
            page += 1
            time.sleep(pause_s)
    return list(out.values())


def get(url, session=requests):
    r = session.get(url, headers=HEADERS, timeout=40)
    r.raise_for_status()
    r.encoding = "utf-8"
    return r.text


def read_page(url, page):
    """Title, date and text of one article, or None when the page has no date."""
    when = re.search(r'published_time"[^>]*content="([^"]+)"|"datePublished"\s*:\s*"([^"]+)"', page)
    if when:
        at = pd.Timestamp(when[1] or when[2])
    elif m := re.search(r"(\d{2}/\d{2}/20\d{2} \d{2}:\d{2} [AP]M)", page):
        at = pd.to_datetime(m[1], format="%d/%m/%Y %I:%M %p")
    else:
        return None
    at = at.tz_localize(MYT) if at.tzinfo is None else at.tz_convert(MYT)
    title = clean_text((re.search(r"(?is)<title[^>]*>(.*?)</title>", page) or ["", ""])[1])
    body = re.sub(r"(?is)<(script|style)\b.*?</\1>", " ", page)
    parts = [t for t in map(clean_text, re.findall(r"(?is)<p\b[^>]*>(.*?)</p>", body)) if len(t) > 40]
    if len(parts) < 3 and (m := re.search(r'"body"\s*:\s*("(?:[^"\\]|\\.)*")', html.unescape(page))):
        parts = [clean_text(json.loads(m[1], strict=False))]
    return {"url": url, "at": at, "title": title, "text": title + ". " + " ".join(parts)}


def skip_words(states):
    names = [n for n in OTHER_STATES if n not in {s.lower() for s in states}]
    return re.compile("|".join(names) + r"|/world/|-dunia/|/sports?/", re.I)


def list_links(pages, since, session=requests, states=APP_STATES):
    """Flood links from sitemaps, following newer sub-sitemaps, or from a flood tag page."""
    skip = skip_words(states)
    months = pd.period_range(since, date.today().isoformat(), freq="M").strftime("%Y-%m")
    todo, links = [u.format(ym=m) for u in pages for m in (months if "{ym}" in u else [""])], {}
    for url in todo:
        try:
            page = get(url, session)
        except requests.RequestException:
            continue  # a month with no list yet
        if "/tag/" in url:
            links.update(dict.fromkeys(f"https://mediaselangor.com{x}" for x in re.findall(r"/\w\w/20\d\d/\d\d/\d+", page)))
        elif "<sitemapindex" in page:
            todo += [u for u, d in re.findall(r"<loc>(.*?article.*?)</loc>\s*<lastmod>(.*?)</lastmod>", page) if d[:10] >= since]
        else:
            found = re.findall(r"<loc>\s*(?:<!\[CDATA\[)?(.*?)(?:\]\]>)?\s*</loc>(?:\s*<lastmod>(.{10}))?", page)
            links.update(dict.fromkeys(u for u, d in found if LINK_WORDS.search(u) and not skip.search(u)
                                       and (not d or d >= since)))
    return list(links)


def open_pages(links, since, session=requests, pause_s=1.0):
    out = []
    for u in links:
        try:
            a = read_page(u, get(u, session))
        except (requests.RequestException, ValueError):
            a = None
        if a and a["at"].strftime("%Y-%m-%d") >= since:
            out.append(a)
        time.sleep(pause_s)
    return out


def load_places(path, session=requests, boxes=APP_BOX):
    if not path.exists():
        parts = "".join(f"node{PLACE_KINDS}{b};" for b in boxes)
        r = session.post(OVERPASS, data={"data": f"[out:json][timeout:70];({parts});out;"}, headers=HEADERS, timeout=90)
        r.raise_for_status()
        rows = [(e["tags"]["name"], e["lat"], e["lon"]) for e in r.json()["elements"]]
        path.parent.mkdir(parents=True, exist_ok=True)
        pd.DataFrame(rows, columns=["name", "lat", "lon"]).to_csv(path, index=False)
    return list(pd.read_csv(path).itertuples(index=False, name=None))


def place_index(places, stations):
    """Name to position. A name used in two places over 10 km apart is dropped, because news cannot tell them apart."""
    rows = [(n.strip(), la, lo) for n, la, lo in places]
    rows += [(re.sub(r"\s*\(.*?\)|,.*", "", s["name"]).strip().title(), s["lat"], s["lon"]) for s in stations
             if s.get("lat") is not None]
    found, unclear = {}, set()
    for name, la, lo in rows:
        if len(name) < 4:
            continue
        if name in found and distance_km(*found[name], la, lo) > MAX_KM:
            unclear.add(name)
        found.setdefault(name, (la, lo))
    return {n: p for n, p in found.items() if n not in unclear}


def places_in(text, index, pattern=None):
    """Places written close to a flood word."""
    pattern = pattern or name_pattern(index)
    spots = [m.start() for m in FLOOD.finditer(text)]
    return {m.group(1) for m in pattern.finditer(text) if any(abs(m.start() - x) <= NEAR_TEXT for x in spots)}


def name_pattern(index):
    return re.compile(r"\b(" + "|".join(re.escape(n) for n in sorted(index, key=len, reverse=True)) + r")\b")


def days_named(text):
    return {(MONTHS[(m[2] or m[3]).lower()], int(m[1] or m[4])) for m in DAY.finditer(text)}


def in_time(at, article):
    """Published within two days, or a later report that names the day."""
    if at - BEFORE <= article["at"] <= at + AFTER:
        return True
    local = at.tz_convert(MYT)
    return article["at"] > at and (local.month, local.day) in article["days"]


def match(cases, articles, stations, index):
    s = {x["id"]: x for x in stations}
    pattern = name_pattern(index)
    for a in articles:
        a["places"], a["days"] = places_in(a["text"], index, pattern), days_named(a["text"])
    rows = []
    for c in cases.itertuples():
        st = s[c.station_code]
        for a in articles:
            if not in_time(c.at, a) or st["state"] not in a["text"] and \
                    st["district"].title() not in a["text"]:
                continue
            near = sorted((distance_km(st["lat"], st["lon"], *index[p]), p) for p in a["places"])
            if near and near[0][0] <= MAX_KM:
                rows.append([c.station_code, st["name"], st["district"], c.at.tz_convert(MYT).strftime("%Y-%m-%d %H:%M"),
                             near[0][1], round(near[0][0], 1), a["at"].strftime("%Y-%m-%d %H:%M"), a["title"], a["url"],
                             "", ""])
    return pd.DataFrame(rows, columns=COLUMNS)


def keep_checks(new, path):
    """Carries over what a person already confirmed."""
    if not path.exists():
        return new
    old = pd.read_csv(path, dtype=str, keep_default_na=False).drop_duplicates(KEYS).set_index(KEYS)
    for col in ("confirmed", "note"):
        new[col] = [old[col].get(tuple(r), "") for r in new[KEYS].itertuples(index=False, name=None)]
    return checked_first(new)


def checked_first(df):
    """Rows marked yes come first, then unread rows, then the ones not used. The answer is the first column."""
    order = df["confirmed"].map({"yes": 0, "": 1}).fillna(2)
    front = ["confirmed", "note"]
    return df.iloc[order.argsort(kind="stable")][front + [c for c in df if c not in front]].reset_index(drop=True)


def nearest_state(place, stations):
    return min(stations, key=lambda s: distance_km(place[1], place[2], s["lat"], s["lon"]))["state"]


def load_stations(training=False, data=None):
    if not training:
        rows = json.loads(STATIONS.read_text(encoding="utf-8"))
    else:
        rows = [{"id": s["station_code"], **{k: s[k] for k in ("name", "state", "lat", "lon")},
                 "district": s["district"] or "", **{k: s[f"wl_{k}"] for k in ("normal", "alert", "warning", "danger")}}
                for s in json.loads((Path(data) / "stations.json").read_text(encoding="utf-8")) if thresholds_ok(s)]
    return [s for s in rows if s.get("lat") is not None]


def collect_articles(since, until, states, out=print):
    def one(site):
        try:
            if site in LIST_SITES:
                return site, open_pages(list_links(LIST_SITES[site], since, states=states), since)
            return site, fetch_articles(site, since, until)
        except (requests.RequestException, ValueError) as e:
            return f"::warning::{site} skipped ({type(e).__name__})", []
    articles = []
    with ThreadPoolExecutor(11) as pool:  # one thread for each site, so no site gets two requests at once
        for site, got in pool.map(one, [*SEARCH_SITES, *LIST_SITES]):
            out(f"{site}: {len(got)} articles")
            articles += got
    return articles


# The app shows headlines, so the headline itself must be about a flood and not about policy, money or aid
HEADLINE_FLOOD = re.compile(r"banjir|flood|naik air|air naik|dinaiki air|\bbah\b|\bpps\b|evacuee|tenggelam", re.I)
HEADLINE_OTHER = re.compile(
    r"mitigasi|mitigat|projek|project|risiko|\brisk|rugi|\bloss|\brm ?\d|bantu|\baid\b|desak|call for|urge|told to|adun|\bpbt|"
    r"dana|fund|approve|lulus|peruntuk|punca|cadang|launch|lancar|prevent|kontraktor|santuni|hotspot|siap sedia|siap siaga|"
    r"siaga|elak|tangani|tackl|propos|manage|ancaman|question|langkah|allege|prestasi|insurans|rumah baharu|years|tahun|kapasiti|mysiren|amaran|warning|review|kaji|jelas", re.I)


STATE_NAME = re.compile("|".join([*OTHER_STATES, *APP_STATES, "negeri sembilan", "kuala lumpur"]), re.I)
NOT_PLACES = {"Batu", "Sasaran"}  # everyday words that are also place names


def real_places(text, start, end, pattern):
    """Place names in text[start:end] that are not a fire station, part of a longer name, or in another state."""
    if re.search(r"balai bomba|fire and rescue station", text[start:end], re.I):
        return set()
    out = set()
    for m in pattern.finditer(text, start, end):
        states = STATE_NAME.findall(text, 0, m.start())
        longer = " " not in m[1] and re.match(r" [A-Z][a-z]", text[m.end():])
        if m[1] not in NOT_PLACES and not longer and (not states or states[-1].title() in APP_STATES):
            out.add(m[1])
    return out


def live_rows(articles, stations, index):
    """One row for each article that says a named place near a river station is flooded."""
    pattern, rows = name_pattern(index), []
    districts = {s["district"].title() for s in stations} | {s["state"] for s in stations}
    for a in articles:
        if not HEADLINE_FLOOD.search(a["title"]) or HEADLINE_OTHER.search(a["title"]):
            continue
        if not any(re.search(rf"\b{re.escape(d)}\b", a["text"], re.I) for d in districts):
            continue
        near, text = None, a["text"]
        ends = [m.end() for m in SENTENCE_END.finditer(text)] + [len(text)]
        for start, end in zip([0, *ends], ends):
            if not FLOOD.search(text, start, end) or NOT_A_FLOOD_NOW.search(text, start, end):
                continue
            for name in sorted(real_places(text, start, end, pattern)):
                for s in stations:
                    km = distance_km(s["lat"], s["lon"], *index[name])
                    if km <= MAX_KM and (near is None or km < near[0]):
                        near = (km, name, s)
        if near:
            km, name, s = near
            rows.append({"url": a["url"], "title": re.sub(r"\s*\|\s*(Malaysiakini|Awani)$", "", a["title"])[:200], "site": re.sub(r"^https://(www\.)?|/.*", "", a["url"]),
                         "published_at": a["at"].tz_convert("UTC").strftime("%Y-%m-%dT%H:%M:%SZ"), "place": name,
                         "state": s["state"], "station_code": s["id"], "station_name": s["name"],
                         "distance_km": round(km, 1)})
    return rows


def run_live(store, now, out=print, articles=None):
    since = (now - timedelta(days=LIVE_DAYS)).strftime("%Y-%m-%d")
    if articles is None:
        articles = collect_articles(since, (now + timedelta(days=1)).strftime("%Y-%m-%d"), APP_STATES, out)
    if not articles:
        raise SystemExit("::error::No news site could be read")
    stations = load_stations()
    rows = live_rows(articles, stations, place_index(load_places(NEWS_DIR / "places.csv"), stations))
    out(f"{len(rows)} of {len(articles)} articles name a flooded place near a station")
    if store is not None:
        if rows:
            store.insert("news_reports", rows, ["url"], update_existing=True)
        store.insert("news_run", [{"id": 1, "ran_at": f"{now:%Y-%m-%dT%H:%M:%SZ}"}], ["id"], update_existing=True)
        store.delete("news_reports", [("published_at", f"lt.{(now - timedelta(days=KEEP_NEWS_DAYS)):%Y-%m-%dT%H:%M:%SZ}")])
    return rows


def match_training(a, articles, stations):
    """Place names are matched inside one state, because the same village name is used in several states."""
    places = load_places(NEWS_DIR / "places_training.csv", boxes=TRAINING_BOX)
    state = {p: nearest_state(p, stations) for p in places}
    levels = pd.DataFrame(read_archive(a.data, date.fromisoformat(a.since))[0])
    levels = levels[levels["observed_at"].str[:10] <= a.until]
    cases, parts = danger_cases(levels, stations, "warning"), []
    for name in TRAINING_STATES:
        own = [s for s in stations if s["state"] == name]
        mine = cases[cases["station_code"].isin({s["id"] for s in own})]
        parts.append(match(mine, articles, own, place_index([p for p in places if state[p] == name], own)))
    return cases, pd.concat(parts, ignore_index=True)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--live", action="store_true", help="newest Selangor and Melaka news for the app")
    p.add_argument("--dry-run", action="store_true", help="with --live, store nothing in Supabase")
    p.add_argument("--training", action="store_true", help="the four training states, from Warning up")
    p.add_argument("--since")
    p.add_argument("--until")
    p.add_argument("--data", help="readings archive folder")
    p.add_argument("--out", help="CSV file to write")
    a = p.parse_args()
    if a.live:
        store = None
        if not a.dry_run:
            from .store import Store
            store = Store()
        for r in run_live(store, datetime.now(timezone.utc)):
            print(f"  {r['published_at'][:10]} {r['place']}: {r['title']}")
        return
    if not a.since or not a.until:
        p.error("--since and --until are needed")
    a.data = a.data or str(TRAINING_DIR if a.training else DATA_DIR)
    a.out = a.out or str(NEWS_DIR / ("training_matches.csv" if a.training else "matches.csv"))
    stations = load_stations(a.training, a.data)
    articles = collect_articles(a.since, date.today().isoformat(), TRAINING_STATES if a.training else APP_STATES)
    if a.training:
        cases, found = match_training(a, articles, stations)
    else:
        cases = danger_cases(read_levels(a.data, a.since, a.until), stations)
        found = match(cases, articles, stations, place_index(load_places(NEWS_DIR / "places.csv"), stations))
    out = keep_checks(found, Path(a.out))
    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    out.to_csv(a.out, index=False, encoding="utf-8")
    print(f"{len(cases)} times a river was high, {out.groupby(['station_code', 'danger_at']).ngroups} with a possible news match")


if __name__ == "__main__":
    main()
