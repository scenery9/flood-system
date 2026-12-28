"""Finds news reports near a river that reached Danger. A person must confirm each match.

    python -m jps_logger.news --since 2026-11-17 --until 2026-12-26
"""
import argparse
import html
import json
import re
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import date
from pathlib import Path

import pandas as pd
import requests

from .archive import DATA_DIR
from .jkr import MYT, distance_km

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
OTHER_STATES = re.compile(r"kelantan|terengganu|pahang|johor|kedah|perak|perlis|penang|pinang|sabah|sarawak|/world/|"
                          r"-dunia/|/sports?/", re.I)
MONTHS = {"nov": 11, "dis": 12, "dec": 12, "jan": 1, "feb": 2}
DAY = re.compile(r"\b(\d{1,2})\s+(Nov|Dis|Dec|Jan|Feb)[a-z]*\b(?!\s+20(?!26|27))|\b(Nov|Dec|Jan|Feb)[a-z]*\.?\s+(\d{1,2})\b"
                 r"(?!,?\s+20(?!26|27))")
HEADERS = {"User-Agent": "student-flood-research (reads public news search)"}
OVERPASS = "https://overpass-api.de/api/interpreter"
PLACES_QUERY = ('[out:json][timeout:70];node[place~"^(town|village|suburb|neighbourhood|hamlet|quarter)$"]'
                '[name](2.0,100.75,3.90,102.65);out;')
NEWS_DIR = DATA_DIR / "incidents" / "news"
STATIONS = DATA_DIR.parent / "ml" / "stations_training.json"
FLOOD = re.compile(r"banjir|flood|dinaiki air|ditenggelami|dilimpahi|\bbah\b", re.I)
NEAR_TEXT = 600      # letters between the place and a flood word
MAX_KM = 5.0
CASE_GAP = pd.Timedelta(hours=24)
BEFORE, AFTER = pd.Timedelta(hours=12), pd.Timedelta(hours=48)
KEYS = ["station_code", "danger_at", "place", "url"]
COLUMNS = ["station_code", "station_name", "district", "danger_at", "place", "distance_km", "published_at", "title",
           "url", "confirmed", "note"]


def danger_cases(levels, stations):
    """First reading at Danger after at least 24 hours below it. Far-off sensor values are dropped."""
    s = {x["id"]: x for x in stations}
    df = levels[levels["station_code"].isin(s)].copy()
    danger, normal = (df["station_code"].map({k: v[c] for k, v in s.items()}) for c in ("danger", "normal"))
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


def list_links(pages, since, session=requests):
    """Flood links from sitemaps, following newer sub-sitemaps, or from a flood tag page."""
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
            found = re.findall(r"<loc>\s*(?:<!\[CDATA\[)?(.*?)(?:\]\]>)?\s*</loc>", page)
            links.update(dict.fromkeys(u for u in found if LINK_WORDS.search(u) and not OTHER_STATES.search(u)))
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


def load_places(path, session=requests):
    if not path.exists():
        r = session.post(OVERPASS, data={"data": PLACES_QUERY}, headers=HEADERS, timeout=90)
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
    return new


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--since", required=True)
    p.add_argument("--until", required=True)
    p.add_argument("--data", default=str(DATA_DIR))
    p.add_argument("--out", default=str(NEWS_DIR / "matches.csv"))
    a = p.parse_args()
    stations = [s for s in json.loads(STATIONS.read_text(encoding="utf-8")) if s.get("lat") is not None]
    cases = danger_cases(read_levels(a.data, a.since, a.until), stations)
    today = date.today().isoformat()

    def collect(site):
        try:
            if site in LIST_SITES:
                return site, open_pages(list_links(LIST_SITES[site], a.since), a.since)
            return site, fetch_articles(site, a.since, today)
        except requests.RequestException as e:
            return f"{site} skipped ({type(e).__name__})", []

    articles = []
    with ThreadPoolExecutor(11) as pool:  # one thread for each site, so no site gets two requests at once
        for site, got in pool.map(collect, [*SEARCH_SITES, *LIST_SITES]):
            print(f"{site}: {len(got)} articles", flush=True)
            articles += got
    index = place_index(load_places(NEWS_DIR / "places.csv"), stations)
    out = keep_checks(match(cases, articles, stations, index), Path(a.out))
    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    out.to_csv(a.out, index=False, encoding="utf-8")
    print(f"{len(cases)} times at Danger, {out.groupby(['station_code', 'danger_at']).ngroups} with a possible news match")


if __name__ == "__main__":
    main()
