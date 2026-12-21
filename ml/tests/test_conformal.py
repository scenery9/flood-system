import numpy as np
import pandas as pd
import pytest

from flood_ml.conformal import COVERAGE, band_for, check, fit_band, state_now, width
from flood_ml.features import FILL, SPAN, TARGET
from flood_ml.predict import make_forecast
from flood_ml.train import range_band

from conftest import NOW


def _rows(fill):
    return pd.DataFrame({FILL: fill, SPAN: np.ones(len(fill))})


def test_width_is_the_conformal_quantile():
    # n = 9: ceil(10 * 0.8) = 8, so the 8th smallest error
    assert width(np.arange(1, 10) / 10) == pytest.approx(0.8)
    assert width([]) is None


def test_state_uses_only_the_level_now():
    assert list(state_now(_rows([0.1, 0.5, 0.9, np.nan]))) == ["normal", "high", "high", "normal"]


def test_small_group_borrows_the_wider_overall_width():
    err = np.r_[np.full(100, 0.1), np.full(5, 0.05)]
    band = fit_band(err, _rows(np.r_[np.zeros(100), np.ones(5)]))
    assert band["high"] == band["all"] == pytest.approx(0.1)
    assert band["rows"]["high"] == 5


def test_plain_number_still_works():
    assert list(band_for(0.2, _rows([0.0, 1.0]))) == [0.2, 0.2]


def test_check_counts_hits_and_withholds_a_bad_claim():
    rows = _rows(np.zeros(100)).assign(**{TARGET: np.zeros(100)})
    band = {"coverage": COVERAGE, "normal": 0.1, "high": 0.1}
    good = check(band, np.r_[np.zeros(80), np.ones(20)], rows, TARGET)
    assert good["hit_rate"] == 0.8 and good["claim"]
    bad = check(band, np.r_[np.zeros(50), np.ones(50)], rows, TARGET)
    assert bad["hit_rate"] == 0.5 and not bad["claim"]


@pytest.fixture(scope="module")
def band(trained):
    return range_band(trained["train"], "measured level + rain", list(trained["model"].features))


def test_range_on_practice_data_is_checked(band, trained):
    assert band["normal"] > 0 and band["high"] > 0
    c = check(band, trained["model"].predict(trained["test"]), trained["test"], TARGET)
    assert c["rows"] == len(trained["test"])
    assert 0.6 <= c["hit_rate"] <= 0.97  # near the 80% target on unseen days


def test_forecast_states_coverage_only_when_confirmed(band, trained, clean, stations):
    yes = make_forecast(trained["model"], clean, stations, NOW, band | {"check": {"claim": True}}, True)
    no = make_forecast(trained["model"], clean, stations, NOW, band | {"check": {"claim": False}}, True)
    assert all(s["range_coverage"] == COVERAGE for s in yes["stations"])
    assert all("range_coverage" not in s for s in no["stations"])
    for s in yes["stations"]:
        assert s["low_m"] <= s["predicted_level_m"] <= s["high_m"]
