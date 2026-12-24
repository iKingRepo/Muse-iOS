#!/usr/bin/env python3
"""Patch Reynard's GeckoView parent-process JS so the tweak can set cookies at runtime.

Usage: patch_gecko_cookie_event.py <Reynard.app>
Idempotent; exits non-zero if an expected anchor is missing.
"""
from __future__ import annotations

import sys
from pathlib import Path

MARKER = "GeckoView:MuseSetCookies"
FUNC_MARKER = "function museSetCookies("

FUNC = r'''function museSetCookies(payloadJSON) {
  try {
    const payload = JSON.parse(payloadJSON || "{}");
    const contextId = payload.contextId || "";
    if (!contextId) {
      warn`MuseSetCookies missing contextId`;
      return;
    }
    const attrs = { geckoViewSessionContextId: contextId };
    if (payload.replace !== false) {
      Services.cookies.removeCookiesWithOriginAttributes(JSON.stringify(attrs));
    }
    let added = 0;
    for (const c of payload.cookies || []) {
      if (!c || !c.host || !c.name) {
        continue;
      }
      const expiry = Number(c.expiry || 0);
      try {
        Services.cookies.add(
          c.host,
          c.path || "/",
          c.name,
          c.value || "",
          !!c.isSecure,
          !!c.isHttpOnly,
          expiry <= 0,
          expiry,
          attrs,
          Number(c.sameSite || 0),
          Number(c.schemeMap || 0),
          !!c.isPartitionedAttributeSet
        );
        added++;
      } catch (e) {
        warn`MuseSetCookies add failed ${c.name}: ${e}`;
      }
    }
    debug`MuseSetCookies context=${contextId} added=${added}`;
  } catch (e) {
    warn`MuseSetCookies failed: ${e}`;
  }
}

'''

CASE = '''      case "GeckoView:MuseSetCookies": {
        museSetCookies(aData && aData.payload);
        break;
      }
'''


def patch_startup(path: Path) -> bool:
    text = path.read_text(encoding="utf-8")
    if f'"{MARKER}"' in text:
        return False
    anchor = '            "GeckoView:ClearSessionContextData",\n'
    if anchor not in text:
        raise SystemExit(f"anchor missing in {path}")
    text = text.replace(anchor, anchor + f'            "{MARKER}",\n', 1)
    path.write_text(text, encoding="utf-8")
    return True


def patch_storage(path: Path) -> bool:
    text = path.read_text(encoding="utf-8")
    if FUNC_MARKER in text and MARKER in text:
        return False
    if FUNC_MARKER not in text:
        class_anchor = "export const GeckoViewStorageController = {"
        if class_anchor not in text:
            raise SystemExit(f"anchor missing in {path}")
        text = text.replace(class_anchor, FUNC + class_anchor, 1)
    if f'case "{MARKER}"' not in text:
        case_anchor = '      case "GeckoView:ClearSessionContextData": {'
        if case_anchor not in text:
            raise SystemExit(f"case anchor missing in {path}")
        text = text.replace(case_anchor, CASE + case_anchor, 1)
    path.write_text(text, encoding="utf-8")
    return True


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch_gecko_cookie_event.py <Reynard.app>")
    app = Path(sys.argv[1])
    fw = app / "Frameworks/GeckoView.framework/Frameworks"
    startup = fw / "moz-src/mobile/shared/components/geckoview/GeckoViewStartup.sys.mjs"
    storage = fw / "modules/GeckoViewStorageController.sys.mjs"
    for p in (startup, storage):
        if not p.is_file():
            raise SystemExit(f"missing {p}")
    a = patch_startup(startup)
    b = patch_storage(storage)
    print(f"patched startup={a} storage={b} app={app}")


if __name__ == "__main__":
    main()
