#!/usr/bin/env python3
"""Apply the account-context attribute before Gecko creates a browser frame loader."""
from __future__ import annotations
import pathlib
import sys


def patch(path: pathlib.Path) -> None:
    text = path.read_text(encoding="utf-8")
    marker = 'browser.setAttribute("geckoViewSessionContextId", settings.sessionContextId);'
    anchor = '  browser.setAttribute("remote", "true");\n'
    if text.count(anchor) != 1:
        raise SystemExit(f"expected one createBrowser remote attribute, found {text.count(anchor)}: {path}")
    if text.count(marker) > 1:
        raise SystemExit(f"expected at most one account-context attribute, found {text.count(marker)}: {path}")

    if marker in text:
        if text.index(marker) < text.index(anchor):
            print(f"already patched before remote mode: {path}")
            return
        old_block = anchor + '''  // Apply the session container before insertion creates the frame loader.
  // GeckoViewNavigation.onInitBrowser runs after createBrowser and is too late
  // for the initial origin attributes, cookies and localStorage.
  if (settings.sessionContextId != null) {
    browser.setAttribute("geckoViewSessionContextId", settings.sessionContextId);
  }
'''
        if text.count(old_block) != 1:
            raise SystemExit(f"found context attribute after remote, but not the known patch block: {path}")
        text = text.replace(old_block, anchor, 1)

    insertion = '''  // Set the account container before remote mode and before DOM insertion.
  // nsFrameLoader reads this XUL attribute when the browser binds to the document.
  if (settings.sessionContextId != null) {
    browser.setAttribute("geckoViewSessionContextId", settings.sessionContextId);
  }
'''
    text = text.replace(anchor, insertion + anchor, 1)

    # The XUL frame loader reads this attribute when the browser is inserted.
    # Keep this check tied to the unique remote attribute in createBrowser.
    remote_at = text.index(anchor)
    attr_at = text.index(marker)
    if text.count(marker) != 1 or not (remote_at - 500 < attr_at < remote_at):
        raise SystemExit("session context attribute is not immediately before createBrowser remote mode")
    path.write_text(text, encoding="utf-8")
    print(f"patched account context before remote mode: {path}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch_geckoview_context.py <geckoview.js>")
    patch(pathlib.Path(sys.argv[1]))
