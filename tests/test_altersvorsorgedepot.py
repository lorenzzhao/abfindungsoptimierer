"""Gestaltung Altersvorsorgedepot (from 2027): Zulage, Sonderausgabenabzug, Günstigerprüfung, XML.

The legal values are taken from guides, not from the law text, and are flagged as unchecked in the legal XML.
"""

import pytest

from abfindung.engine.income_tax import children_tax
from abfindung.engine.scenario import run
from abfindung.engine.settings import add_gestaltung, from_personal, to_personal
from abfindung.io import load_personal
from abfindung.io.personal_writer import save_personal


@pytest.fixture()
def s(personal, legal):
    return from_personal(personal, legal)


def _zulage(r, year=2027):
    return sum(t.value for k, t in r.rs.items() if k.startswith("avd_") and k.endswith(str(year)))


def _run(s, legal, entries):
    t = s.copy()
    for year, betrag, person in entries:
        add_gestaltung(t, "avd", year, betrag=betrag, person=t.persons[person].id)
    return t, run(t, legal)


def test_no_entry_no_results(s, legal):
    r = run(s, legal)
    assert not [k for k in r.rs if k.startswith("avd_")]


def test_zulage_deduction_and_saldo(s, legal):
    r0 = run(s, legal)
    t, r = _run(s, legal, [(2027, 1800, 0)])
    kids = children_tax(t, 2027)
    zulage = 360 * 0.5 + (1800 - 360) * 0.25 + kids * 300
    assert _zulage(r) == pytest.approx(zulage)
    assert r.gebunden - r0.gebunden == pytest.approx(1800)  # Gegenwert 100 %: bound wealth, no expense
    d_tax = sum(r.tax_by_year.values()) - sum(r0.tax_by_year.values())
    assert d_tax < 0  # the deduction lowers the tax even after the Günstigerprüfung
    assert r.saldo - r0.saldo == pytest.approx(-d_tax + zulage)  # tax effect + Zulage valued with the Gegenwert
    t_avd = next(t for k, t in r.rs.items() if k.startswith("avd_"))
    assert "R_Altersvorsorgedepot" in t_avd.rules and "unsicher" in t_avd.flags
    assert "ungeprueft" in t_avd.flags  # the legal values are flagged unchecked


def test_guenstigerpruefung_reduces_relief_by_the_zulage(s, legal):
    _, r = _run(s, legal, [(2027, 1800, 0)])
    u = next(v for (k, y), v in r.units.items() if y == 2027 and v.avd_abzug)
    relief = u.tax_for(extra_income=u.avd_abzug) - (u.est + u.soli + u.kist)
    assert u.avd_anrechnung == pytest.approx(min(relief, u.avd_zulage))
    assert u.total == pytest.approx(u.est + u.soli + u.kist + u.avd_anrechnung)


def test_below_minimum_contribution_gives_no_zulage(s, legal):
    t, r = _run(s, legal, [(2027, 100, 0)])
    assert _zulage(r) == 0


def test_child_zulage_only_once_per_household(s, legal):
    t, r1 = _run(s, legal, [(2027, 1800, 0)])
    _, r2 = _run(s, legal, [(2027, 1800, 0), (2027, 1800, 1)])
    kids = children_tax(t, 2027)
    assert kids > 0
    assert _zulage(r2) == pytest.approx(_zulage(r1) + 540)  # second person: basic Zulage only


def test_before_2027_has_no_effect_and_warns(s, legal):
    r0 = run(s, legal)
    _, r = _run(s, legal, [(2026, 1800, 0)])
    assert r.saldo == pytest.approx(r0.saldo)
    assert any("erst ab 2027" in w[0] for w in r.warnings)


def test_xml_roundtrip_keeps_person_and_kind(s, legal, personal, tmp_path):
    t = s.copy()
    add_gestaltung(t, "avd", 2027, betrag=1200, person=t.persons[1].id)
    out = save_personal(to_personal(t, personal), tmp_path / "p.xml")  # validated against the schema
    assert "Altersvorsorgedepot" in out.read_text(encoding="utf-8")
    t2 = from_personal(load_personal(out), legal)
    g = next(g for _, g in t2.measures.items.items() if g.typ == "avd")
    assert g.betrag == 1200 and g.person == t.persons[1].id and g.jahr == 2027
