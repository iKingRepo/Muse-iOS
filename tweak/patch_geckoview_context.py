#!/usr/bin/env python3
"""Apply the account-context attribute before Gecko creates a browser frame loader."""
from __future__ import annotations
import pathlib
import sys


def patch(path: pathlib.Path) -> None:
    text = path.read_text(encoding="utf-8")
    marker = '  browser.setAttribute("geckoViewSessionContextId", settings.sessionContextId);'
    if marker in text:
        print(f"already patched: {path}")
        return

    anchor = '  browser.setAttribute("remote", "true");\n'
    if text.count(anchor) != 1:
        raise SystemExit(f"expected one createBrowser remote attribute, found {text.count(anchor)}: {path}")
    insertion = anchor + '''  // Apply the session container before insertion creates the frame loader.
  // GeckoViewNavigation.onInitBrowser runs after createBrowser and is too late
  // for the initial origin attributes, cookies and localStorage.
  if (settings.sessionContextId != null) {
    browser.setAttribute("geckoViewSessionContextId", settings.sessionContextId);
  }
'''
    text = text.replace(anchor, insertion, 1)

    # Validate against the unique createBrowser anchor. The file contains
    # unrelated appendChild(browser) calls, so a whole-file DOM comparison
    # produces false failures.
    anchor_at = text.index(anchor)
    attr_at = text.index(marker)
    if not (anchor_at < attr_at < anchor_at + len(insertion)):
        raise SystemExit("session context attribute was not inserted after createBrowser remote")
    path.write_text(text, encoding="utf-8")
    print(f"patched early session context: {path}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch_geckoview_context.py <geckoview.js>")
    patch(pathlib.Path(sys.argv[1]))
