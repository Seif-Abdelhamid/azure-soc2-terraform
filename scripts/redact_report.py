#!/usr/bin/env python3
"""Make a Prowler report safe to publish.

Replaces account identifiers and directory details with placeholders while keeping
every finding, check ID, status, severity and resource type intact:

  * every GUID (subscription, tenant, object/principal, role-assignment IDs)
  * e-mail addresses / user principal names
  * *.onmicrosoft.com tenant domains
  * any extra literal strings passed with --also (e.g. a tenant display name)

Usage:
  python3 scripts/redact_report.py IN OUT [--also "Some Tenant Name" ...]

After writing OUT it re-scans it and exits non-zero if anything that looks like a
GUID, e-mail or onmicrosoft domain survived, so a bad redaction can't be published.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

GUID = re.compile(r"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b")
EMAIL = re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")
TENANT_DOMAIN = re.compile(r"\b[A-Za-z0-9-]+\.onmicrosoft\.com\b", re.IGNORECASE)


def redact(text: str, extra: list[str]) -> tuple[str, dict[str, int]]:
    """Return the redacted text and how many replacements each rule made."""
    counts = {}
    for label, pattern, repl in (
        ("guid", GUID, "[REDACTED-ID]"),
        ("email", EMAIL, "[REDACTED-USER]"),
        ("tenant-domain", TENANT_DOMAIN, "[REDACTED-TENANT].onmicrosoft.com"),
    ):
        text, n = pattern.subn(repl, text)
        counts[label] = n
    for literal in extra:
        n = text.count(literal)
        text = text.replace(literal, "[REDACTED-ORG]")
        counts[f"literal:{literal[:12]}"] = n
    return text, counts


def leftovers(text: str, extra: list[str]) -> list[str]:
    """List anything identifying that survived redaction."""
    found = [m.group(0) for p in (GUID, EMAIL) for m in p.finditer(text)]
    found += [m.group(0) for m in TENANT_DOMAIN.finditer(text) if not m.group(0).startswith("[REDACTED")]
    found = [f for f in found if "REDACTED" not in f]
    found += [e for e in extra if e in text]
    return found


def main() -> int:
    """Redact SRC into DST and fail if anything identifying is left."""
    ap = argparse.ArgumentParser()
    ap.add_argument("src", type=Path)
    ap.add_argument("dst", type=Path)
    ap.add_argument("--also", action="append", default=[], help="extra literal to redact")
    a = ap.parse_args()

    out, counts = redact(a.src.read_text(encoding="utf-8", errors="replace"), a.also)
    a.dst.write_text(out, encoding="utf-8")
    print(f"{a.src} -> {a.dst}: " + ", ".join(f"{k}={v}" for k, v in counts.items()))

    bad = leftovers(a.dst.read_text(encoding="utf-8"), a.also)
    if bad:
        print(f"REDACTION INCOMPLETE ({len(bad)} leftovers), e.g. {sorted(set(bad))[:5]}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
