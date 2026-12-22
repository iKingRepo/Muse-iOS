#!/usr/bin/env python3
"""Apply the Muse account-context handoff before Gecko creates a browser frame loader.

The upstream Reynard GeckoView framework hard-codes `sessionContextId` to nil in
`GeckoSession.open()`. Muse therefore carries the account container in the
Gecko session id, which becomes the chrome window name, and this patch derives
`gvctx...` from `window.name` before `createBrowser()` runs.
"""
from __future__ import annotations
import pathlib
import sys

REMOTE = '  browser.setAttribute("remote", "true");\n'
ATTR_MARKER = 'browser.setAttribute("geckoViewSessionContextId", settings.sessionContextId);'
INIT_ANCHOR = "    const browser = createBrowser(this.settings);\n"
INIT_MARKER = "const museMatch = /^muse([0-9a-fA-F]+)-[0-9a-fA-F]{32}$/.exec(window.name);"

INIT_BLOCK = '''    let museSettings = this.settings;
    if (window.name) {
      const museMatch = /^muse([0-9a-fA-F]+)-[0-9a-fA-F]{32}$/.exec(window.name);
      if (museMatch) {
        museSettings = Object.assign({}, this.settings, {
          sessionContextId: ("gvctx" + museMatch[1]).toLowerCase(),
        });
      }
    }
    const browser = createBrowser(museSettings);
'''


ACTOR_ANCHOR = """    },
  ]);

  // Allows actors to access ModuleManager."""

ACTOR_BLOCK = """    },
    {
      name: "MuseProfile",
      onInit: {
        actors: {
          MuseProfile: {
            parent: { esModuleURI: "resource:///actors/MuseProfileParent.sys.mjs" },
            child: {
              esModuleURI: "resource:///actors/MuseProfileChild.sys.mjs",
              events: {
                DOMContentLoaded: {},
                pageshow: { mozSystemGroup: true },
              },
            },
            allFrames: false,
            messageManagerGroups: ["browsers"],
            safeForUntrustedWebProcess: true,
          },
        },
      },
    },
  ]);

  // Allows actors to access ModuleManager."""


def patch(path: pathlib.Path) -> None:
    text = path.read_text(encoding="utf-8")

    # 1) ModuleManager.init: derive the account container from the window name.
    if text.count(INIT_MARKER) > 1:
        raise SystemExit(
            f"expected at most one account handoff block, found {text.count(INIT_MARKER)}: {path}"
        )
    if INIT_MARKER not in text:
        if text.count(INIT_ANCHOR) != 1:
            raise SystemExit(
                f"expected one ModuleManager createBrowser call, found {text.count(INIT_ANCHOR)}: {path}"
            )
        text = text.replace(INIT_ANCHOR, INIT_BLOCK, 1)

    # 2) createBrowser: set the attribute before remote mode and DOM insertion.
    if text.count(REMOTE) != 1:
        raise SystemExit(f"expected one createBrowser remote attribute, found {text.count(REMOTE)}: {path}")
    if text.count(ATTR_MARKER) > 1:
        raise SystemExit(f"expected at most one account-context attribute, found {text.count(ATTR_MARKER)}: {path}")

    if ATTR_MARKER in text:
        if text.index(ATTR_MARKER) < text.index(REMOTE):
            print(f"already patched before remote mode: {path}")
        else:
            old_block = REMOTE + '''  // Apply the session container before insertion creates the frame loader.
  // GeckoViewNavigation.onInitBrowser runs after createBrowser and is too late
  // for the initial origin attributes, cookies and localStorage.
  if (settings.sessionContextId != null) {
    browser.setAttribute("geckoViewSessionContextId", settings.sessionContextId);
  }
'''
            if text.count(old_block) != 1:
                raise SystemExit(f"found context attribute after remote, but not the known patch block: {path}")
            text = text.replace(old_block, REMOTE, 1)

    if ATTR_MARKER not in text:
        insertion = '''  // Set the account container before remote mode and before DOM insertion.
  // nsFrameLoader reads this XUL attribute when the browser binds to the document.
  if (settings.sessionContextId != null) {
    browser.setAttribute("geckoViewSessionContextId", settings.sessionContextId);
  }
'''
        text = text.replace(REMOTE, insertion + REMOTE, 1)

    # Final invariants: exactly one handoff, one attribute, before remote mode.
    if text.count(INIT_MARKER) != 1:
        raise SystemExit(f"account handoff block missing: {path}")
    if text.count(ATTR_MARKER) != 1:
        raise SystemExit(f"account context attribute missing: {path}")
    remote_at = text.index(REMOTE)
    attr_at = text.index(ATTR_MARKER)
    if not (remote_at - 500 < attr_at < remote_at):
        raise SystemExit("session context attribute is not immediately before createBrowser remote mode")
    if text.count("const browser = createBrowser(museSettings);") != 1:
        raise SystemExit("createBrowser is not using the account settings override")

    # 3) Register the Muse profile/quota actor alongside the built-in actors.
    if 'name: "MuseProfile"' not in text:
        if text.count(ACTOR_ANCHOR) != 1:
            raise SystemExit(f"expected one ModuleManager actor anchor, found {text.count(ACTOR_ANCHOR)}: {path}")
        text = text.replace(ACTOR_ANCHOR, ACTOR_BLOCK, 1)
    if text.count('name: "MuseProfile"') != 1:
        raise SystemExit(f"MuseProfile actor registration missing: {path}")

    path.write_text(text, encoding="utf-8")
    print(f"patched account handoff and context attribute: {path}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch_geckoview_context.py <geckoview.js>")
    patch(pathlib.Path(sys.argv[1]))
