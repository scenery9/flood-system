import pandas as pd

from jps_logger import news

ST = [{"id": "A", "name": "PEKAN MERU (F2)", "state": "Selangor", "district": "KLANG", "lat": 3.136, "lon": 101.439,
       "normal": 1.0, "danger": 3.0}]


def levels(*rows):
    return pd.DataFrame([("A", t, v) for t, v in rows], columns=["station_code", "observed_at", "level_m"])


def article(text, at="2026-12-02 10:00"):
    return {"url": "u", "title": "t", "text": text, "at": pd.Timestamp(at, tz=news.MYT)}


def test_a_new_case_needs_24_hours_below_danger():
    got = news.danger_cases(levels(("2026-12-01T12:00:00Z", 3.1), ("2026-12-01T20:00:00Z", 3.2),
                                   ("2026-12-03T12:00:00Z", 3.0), ("2026-12-04T00:00:00Z", 99.0)), ST)
    assert [str(t)[:10] for t in got["at"]] == ["2026-12-01", "2026-12-03"]


def test_match_needs_a_flood_word_near_the_place_the_date_and_the_state():
    cases = news.danger_cases(levels(("2026-12-01T12:00:00Z", 3.1)), ST)
    index = news.place_index([("Meru", 3.14, 101.45)], ST)
    good = "Selangor: Banjir melanda Taman Daya Meru semalam."
    assert len(news.match(cases, [article(good)], ST, index)) == 1
    assert news.match(cases, [article(good, "2026-12-09 10:00")], ST, index).empty
    assert news.match(cases, [article("Banjir melanda Meru, Perak.")], ST, index).empty
    assert news.match(cases, [article("Selangor: Pasar Meru dibuka." + " x" * 400 + " Banjir di Kedah.")], ST, index).empty


def test_a_name_used_in_two_far_places_is_dropped():
    index = news.place_index([("Taman Indah", 3.0, 101.4), ("Taman Indah", 2.2, 102.2), ("Meru", 3.1, 101.4)], ST)
    assert "Taman Indah" not in index and "Meru" in index and "Pekan Meru" in index


def test_checks_by_a_person_survive_a_new_run(tmp_path):
    row = ["A", "PEKAN MERU", "KLANG", "2026-12-01 20:00", "Meru", 1.0, "2026-12-02 10:00", "t", "u", "", ""]
    old = pd.DataFrame([row], columns=news.COLUMNS).assign(confirmed="yes", note="JPS list")
    old.to_csv(tmp_path / "m.csv", index=False)
    got = news.keep_checks(pd.DataFrame([row], columns=news.COLUMNS), tmp_path / "m.csv")
    assert got.loc[0, ["confirmed", "note"]].tolist() == ["yes", "JPS list"]


def test_a_later_report_matches_only_when_it_names_the_day():
    cases = news.danger_cases(levels(("2026-12-01T12:00:00Z", 3.1)), ST)
    index = news.place_index([("Meru", 3.14, 101.45)], ST)
    late = "Selangor: Banjir di Meru pada {} menjejaskan penduduk."
    assert len(news.match(cases, [article(late.format("1 Disember"), "2026-12-20 10:00")], ST, index)) == 1
    assert news.match(cases, [article(late.format("1 Disember 2024"), "2026-12-20 10:00")], ST, index).empty
    assert news.match(cases, [article(late.format("9 Disember"), "2026-12-20 10:00")], ST, index).empty


def test_reads_an_article_from_paragraphs_or_from_page_data():
    p = "<p>" + "Banjir melanda kawasan Meru petang tadi dan jalan ditutup." + "</p>"
    a = news.read_page("u", '<title>T</title><meta property="article:published_time" content="2026-12-01T18:47:33+08:00">' + p * 3)
    assert a["at"].day == 1 and "Meru" in a["text"]
    data = '<title>T</title>"datePublished":"2026-12-01T20:00:00Z" <x :a="{&quot;body&quot;:&quot;\\u003Cp\\u003EFlood in Meru&quot;}">'
    b = news.read_page("u", data)
    assert (b["at"].day, b["at"].hour) == (2, 4) and "Flood in Meru" in b["text"]
    assert news.read_page("u", "<title>no date</title>") is None


def test_list_links_keeps_flood_links_and_follows_new_lists():
    pages = {"i": "<sitemapindex><loc>article-new</loc><lastmod>2026-12-01</lastmod><loc>article-old</loc><lastmod>2020-01-01</lastmod>",
             "article-new": "<loc>/a/flash-floods-klang</loc><loc>/a/floods-in-kelantan</loc><loc>/a/budget</loc>"}

    class Web:
        def get(self, url, **_):
            class R:
                text = pages[url]
                def raise_for_status(self): pass
            return R()
    assert news.list_links(["i"], "2026-11-17", Web()) == ["/a/flash-floods-klang"]
