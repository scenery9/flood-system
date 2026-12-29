from datetime import datetime, timezone

import pandas as pd
import pytest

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


def test_rows_marked_yes_come_first():
    row = ["A", "s", "d", "t", "p", 1.0, "t", "t"]
    df = pd.DataFrame([row + [u, c, ""] for u, c in (("1", "not used"), ("2", ""), ("3", "yes"))], columns=news.COLUMNS)
    got = news.checked_first(df)
    assert got["url"].tolist() == ["3", "2", "1"] and list(got)[:2] == ["confirmed", "note"]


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


def shown(text, title="Banjir di Meru", at="2026-12-02 10:00"):
    a = {**article(text, at), "title": title, "url": "https://www.kosmo.com.my/a"}
    return news.live_rows([a], ST, news.place_index([("Meru", 3.14, 101.45)], ST))


def test_the_app_gets_a_headline_with_its_place_and_station():
    row = shown("KLANG: Banjir melanda kawasan Meru petang tadi.", "Banjir di Meru | Awani")[0]
    assert (row["title"], row["place"], row["state"], row["station_code"]) == ("Banjir di Meru", "Meru", "Selangor", "A")
    assert (row["site"], row["published_at"]) == ("kosmo.com.my", "2026-12-02T02:00:00Z")


def test_the_app_never_gets_news_that_is_not_a_flood_near_a_station():
    assert not shown("KLANG: Pasar di Meru dibuka. Banjir melanda Kapar.")  # flood in another sentence
    assert not shown("KLANG: Banjir di Meru.", "Projek tebatan banjir Meru")  # about a project
    assert not shown("KLANG: Banjir dimaklumkan kepada Balai Bomba Meru.")  # a fire station
    assert not shown("Perak: Banjir melanda Meru petang tadi, kata Selangor.")  # another state
    assert not shown("Banjir melanda Meru petang tadi.")  # no district or state


class FakeStore:
    def __init__(self):
        self.calls = []

    def insert(self, table, rows, conflict, update_existing=False):
        self.calls.append(("insert", table, len(rows)))

    def delete(self, table, filters):
        self.calls.append(("delete", table, filters[0][1]))


def test_a_run_saves_the_check_time_even_without_flood_news():
    store, now = FakeStore(), datetime(2026, 12, 20, tzinfo=timezone.utc)
    assert news.run_live(store, now, lambda _: None, [article("Pasar Meru dibuka.")]) == []
    assert store.calls == [("insert", "news_run", 1), ("delete", "news_reports", "lt.2026-12-06T00:00:00Z")]


def test_no_check_time_is_saved_when_no_site_could_be_read():
    store = FakeStore()
    with pytest.raises(SystemExit):
        news.run_live(store, datetime(2026, 12, 20, tzinfo=timezone.utc), lambda _: None, [])
    assert store.calls == []


def test_list_links_skips_pages_that_have_not_changed():
    class Web:
        def get(self, url, **_):
            class R:
                text = ("<loc>/a/banjir-new</loc><lastmod>2026-12-01T00:00</lastmod>"
                        "<loc>/a/banjir-old</loc><lastmod>2026-10-01T00:00</lastmod>")
                def raise_for_status(self): pass
            return R()
    assert news.list_links(["i"], "2026-11-17", Web()) == ["/a/banjir-new"]


def test_training_states_keep_their_own_links():
    assert news.skip_words(news.APP_STATES).search("/a/floods-in-kelantan")
    assert not news.skip_words(news.TRAINING_STATES).search("/a/floods-in-kelantan")
