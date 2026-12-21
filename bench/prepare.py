"""Compile UI logic against an in-memory store and a synthetic display."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / ".build" / "peripheral"


def fixture(source):
    for before, after in (
        ("UserDefaults.standard", "PanelDefaults.standard"),
        ("Locale.preferredLanguages", "PanelLocale.preferredLanguages"),
        ("extension PreferencesApp {", "extension Layout {"),
        ("NSScreen.", "Display."),
    ):
        if before not in source:
            raise ValueError(f"check fixture substitution for {before}")
        source = source.replace(before, after)
    return source + (ROOT / "bench/Badge.swift").read_text()


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    reference = (ROOT / "bench/Reference.swift").read_text()
    localization = (ROOT / "mac/Localization.swift").read_text()
    anchor = (ROOT / "mac/Anchor.swift").read_text()
    candidate = "import AppKit\n" + localization + "\n\n" + anchor.removeprefix("import AppKit\n")
    (OUT / "baseline.swift").write_text(fixture(reference))
    (OUT / "candidate.swift").write_text(fixture(candidate))
