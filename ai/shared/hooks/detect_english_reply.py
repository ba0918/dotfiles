#!/usr/bin/env python3
"""Stop hook: block a reply whose final text is English and ask for a Japanese rewrite.

Claude Code only (it reads the Claude Code transcript JSONL). Only the final
message of the reply is judged, the one the user sees. It is taken from the hook
input's `last_assistant_message`; the transcript's last assistant text is only a
fallback, because the final message may not be written to the transcript yet
when the hook runs (an English report passed that way). Earlier texts of the
turn are not judged: once rewritten they stay in the transcript, and judging
them again would block every later stop (for example after a task notification).

Judgement: code fences, inline code, URLs and paths are removed, then the text
is English when it has at least MIN_LATIN Latin letters and the Japanese share
(hiragana, katakana, kanji) of Japanese + Latin letters is below MIN_JA_RATIO.

Subagents are excluded: their text goes to the caller, not the user, and may
be English. The hook is registered on Stop only (subagents fire SubagentStop),
ignores a SubagentStop event if one is routed here, and skips sidechain entries.

To avoid an endless loop, the hook gives up after MAX_RETRIES consecutive blocks
of its own. The count restarts at a user prompt and at any assistant text that
is not English (a successful rewrite), because a long turn driven by agent
messages (recorded with isMeta, so not a prompt) can need several separate
rewrites.

Pure logic lives in `judge()` and `decide()` so it is testable without I/O.

    python3 -I detect_english_reply.py --scan TRANSCRIPT
prints every assistant text the hook would block, for tuning the thresholds.
"""

import json
import re
import sys
from typing import Iterable, NamedTuple

MIN_LATIN = 40
MIN_JA_RATIO = 0.1
MAX_RETRIES = 2
MARKER = "[detect_english_reply]"

_JA_RE = re.compile(r"[぀-ヿ㐀-鿿ｦ-ﾟ]")
_LATIN_RE = re.compile(r"[A-Za-z]")
_STRIP_RES = [
    re.compile(r"```.*?```", re.S),
    re.compile(r"`[^`\n]*`"),
    re.compile(r"https?://\S+"),
    re.compile(r"(?:[\w.~-]*/)+[\w.-]+", re.A),
]


class Verdict(NamedTuple):
    english: bool
    ja: int
    latin: int


def judge(text: str) -> Verdict:
    """Classify one text block. Pure function."""
    for pattern in _STRIP_RES:
        text = pattern.sub(" ", text)
    ja = len(_JA_RE.findall(text))
    latin = len(_LATIN_RE.findall(text))
    if latin < MIN_LATIN:
        return Verdict(False, ja, latin)
    return Verdict(ja / (ja + latin) < MIN_JA_RATIO, ja, latin)


def _texts(content) -> list[str]:
    if isinstance(content, str):
        return [content]
    if isinstance(content, list):
        return [c.get("text", "") for c in content if isinstance(c, dict) and c.get("type") == "text"]
    return []


def _is_prompt(entry: dict) -> bool:
    """A user entry that starts new work: a typed prompt, a paste, a task notification.

    Tool results carry no text blocks; hook feedback is recorded with isMeta.
    """
    if entry.get("type") != "user" or entry.get("isMeta"):
        return False
    return any(t.strip() for t in _texts(entry.get("message", {}).get("content")))


def _is_own_feedback(entry: dict) -> bool:
    if entry.get("type") != "user" or not entry.get("isMeta"):
        return False
    return any(MARKER in t for t in _texts(entry.get("message", {}).get("content")))


def decide(entries: Iterable[dict], last_message: str | None = None) -> str | None:
    """Return the block reason, or None to let the stop through.

    `last_message` is the hook input's final message; when absent or empty the
    last assistant text of the transcript entries is judged instead.
    """
    last_text = None
    retries = 0
    for entry in entries:
        if entry.get("isSidechain"):
            continue
        if _is_prompt(entry):
            retries = 0
        elif _is_own_feedback(entry):
            retries += 1
        elif entry.get("type") == "assistant":
            for t in _texts(entry.get("message", {}).get("content")):
                if t.strip():
                    last_text = t
                    if not judge(t).english:
                        retries = 0
    if isinstance(last_message, str) and last_message.strip():
        last_text = last_message
    if last_text is None or retries >= MAX_RETRIES:
        return None
    if not judge(last_text).english:
        return None
    return (
        f"{MARKER} The final message of this reply is in English. "
        "Replies to the user must be in Japanese. "
        "Write the same content again in Japanese (keep technical terms and identifiers as they are). "
        f"It began with: {last_text[:60]!r}"
    )


def _read_entries(path: str) -> Iterable[dict]:
    with open(path, encoding="utf-8") as stream:
        for line in stream:
            try:
                entry = json.loads(line)
            except json.JSONDecodeError:
                continue
            if isinstance(entry, dict):
                yield entry


def _scan(path: str) -> int:
    for entry in _read_entries(path):
        if entry.get("type") != "assistant":
            continue
        for t in _texts(entry.get("message", {}).get("content")):
            verdict = judge(t)
            if verdict.english:
                print(f"BLOCK ja={verdict.ja} latin={verdict.latin} {t[:80]!r}")
    return 0


def main() -> int:
    if len(sys.argv) == 3 and sys.argv[1] == "--scan":
        return _scan(sys.argv[2])
    try:
        event = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return 0
    if not isinstance(event, dict) or event.get("hook_event_name") == "SubagentStop":
        return 0
    path = event.get("transcript_path")
    if not path:
        return 0
    try:
        reason = decide(_read_entries(path), event.get("last_assistant_message"))
    except OSError:
        return 0
    if reason:
        print(json.dumps({"decision": "block", "reason": reason}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
