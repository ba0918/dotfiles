"""Tests for the detect_english_reply Stop hook.

`judge()` covers the language classification; `decide()` covers which text of
the transcript is judged and when the hook stops blocking; the `main()` tests
pin the stdin / stdout contract with Claude Code.
"""

import json
import sys
from io import StringIO

import detect_english_reply
from detect_english_reply import MARKER, decide, judge

ENGLISH = "The reviewers are back and both judged the earlier findings fixed, so I will commit now."
JAPANESE = "レビューが戻ってきて、前の指摘は両方とも修正済みと判定されたからコミットするね。"


def prompt(text):
    return {"type": "user", "message": {"content": text}}


def reply(text):
    return {"type": "assistant", "message": {"content": [{"type": "text", "text": text}]}}


def tool_use():
    return {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Bash"}]}}


def tool_result():
    return {"type": "user", "message": {"content": [{"type": "tool_result", "content": "ok"}]}}


def own_feedback():
    return {"type": "user", "isMeta": True, "message": {"content": f"Stop hook feedback:\n{MARKER} ..."}}


# judge


def test_english_sentence_is_english():
    assert judge(ENGLISH).english


def test_japanese_sentence_is_not_english():
    assert not judge(JAPANESE).english


def test_short_english_is_not_judged():
    assert not judge("Done. Committed.").english


def test_japanese_with_many_technical_terms_is_not_english():
    text = "mise bootstrap --dry-run で collision を確認してから build-settings を流して settings.json を更新したよ。"
    assert not judge(text).english


def test_code_fence_is_ignored():
    code = "```\n" + "def handler(event): return event.get('transcript_path')\n" * 5 + "```"
    assert not judge("直したコードはこれ。\n" + code).english


def test_inline_code_and_url_and_path_are_ignored():
    text = "`some_long_identifier_name_here` と https://example.com/very/long/english/path と ai/shared/hooks/detect_english_reply.py を見てね"
    assert not judge(text).english


def test_path_pattern_does_not_eat_japanese():
    # \w without re.ASCII would match kanji and strip Japanese around a slash
    verdict = judge("日本語/英語 " + ENGLISH)
    assert verdict.ja == 5


# decide


def test_blocks_when_final_text_is_english():
    reason = decide([prompt("直して"), reply(ENGLISH)])
    assert reason is not None
    assert MARKER in reason


def test_passes_when_final_text_is_japanese():
    assert decide([prompt("直して"), reply(JAPANESE)]) is None


def test_only_final_text_is_judged():
    entries = [prompt("直して"), reply(ENGLISH), tool_use(), tool_result(), reply(JAPANESE)]
    assert decide(entries) is None


def test_rewritten_reply_passes_after_task_notification():
    entries = [
        prompt("直して"),
        reply(ENGLISH),
        own_feedback(),
        reply(JAPANESE),
        prompt("<task-notification>agent finished</task-notification>"),
        reply(JAPANESE),
    ]
    assert decide(entries) is None


def test_gives_up_after_max_retries():
    entries = [prompt("直して"), reply(ENGLISH), own_feedback(), reply(ENGLISH), own_feedback(), reply(ENGLISH)]
    assert decide(entries) is None


def test_blocks_again_below_max_retries():
    entries = [prompt("直して"), reply(ENGLISH), own_feedback(), reply(ENGLISH)]
    assert decide(entries) is not None


def test_retry_count_resets_after_successful_rewrite():
    # agent messages are isMeta, so a long turn has no prompt between separate rewrites
    agent_message = {"type": "user", "isMeta": True, "message": {"content": "Another Claude session sent a message"}}
    entries = [
        prompt("直して"),
        reply(ENGLISH), own_feedback(), reply(JAPANESE),
        agent_message, reply(ENGLISH), own_feedback(), reply(JAPANESE),
        agent_message, reply(ENGLISH),
    ]
    assert decide(entries) is not None


def test_retry_count_resets_on_new_prompt():
    entries = [
        prompt("直して"), reply(ENGLISH), own_feedback(), reply(ENGLISH), own_feedback(), reply(ENGLISH),
        prompt("次"), reply(ENGLISH),
    ]
    assert decide(entries) is not None


def test_other_hook_feedback_does_not_count_as_retry():
    other = {"type": "user", "isMeta": True, "message": {"content": "Stop hook feedback:\nlint failed"}}
    entries = [prompt("直して"), reply(ENGLISH), other, other, reply(ENGLISH)]
    assert decide(entries) is not None


def test_sidechain_entries_are_ignored():
    sidechain = reply(ENGLISH) | {"isSidechain": True}
    assert decide([prompt("直して"), reply(JAPANESE), sidechain]) is None


def test_last_message_is_judged_when_transcript_lags():
    # the final message may not be in the transcript yet when the hook runs
    assert decide([prompt("直して"), reply(JAPANESE)], last_message=ENGLISH) is not None


def test_last_message_overrides_transcript_text():
    assert decide([prompt("直して"), reply(ENGLISH)], last_message=JAPANESE) is None


def test_empty_last_message_falls_back_to_transcript():
    assert decide([prompt("直して"), reply(ENGLISH)], last_message="") is not None


def test_retry_cap_applies_to_last_message():
    entries = [prompt("直して"), reply(ENGLISH), own_feedback(), reply(ENGLISH), own_feedback()]
    assert decide(entries, last_message=ENGLISH) is None


def test_no_text_passes():
    assert decide([prompt("直して"), tool_use()]) is None


# main


def run_main(monkeypatch, capsys, event):
    monkeypatch.setattr(sys, "argv", ["detect_english_reply.py"])
    monkeypatch.setattr(sys, "stdin", StringIO(json.dumps(event)))
    assert detect_english_reply.main() == 0
    return capsys.readouterr().out


def write_transcript(tmp_path, entries):
    path = tmp_path / "t.jsonl"
    path.write_text("\n".join(json.dumps(e) for e in entries) + "\nnot json\n", encoding="utf-8")
    return str(path)


def test_main_prints_block_decision(tmp_path, monkeypatch, capsys):
    path = write_transcript(tmp_path, [prompt("直して"), reply(ENGLISH)])
    out = run_main(monkeypatch, capsys, {"hook_event_name": "Stop", "transcript_path": path})
    assert json.loads(out)["decision"] == "block"


def test_main_prints_nothing_for_japanese(tmp_path, monkeypatch, capsys):
    path = write_transcript(tmp_path, [prompt("直して"), reply(JAPANESE)])
    assert run_main(monkeypatch, capsys, {"hook_event_name": "Stop", "transcript_path": path}) == ""


def test_main_judges_last_assistant_message(tmp_path, monkeypatch, capsys):
    path = write_transcript(tmp_path, [prompt("直して"), reply(JAPANESE)])
    event = {"hook_event_name": "Stop", "transcript_path": path, "last_assistant_message": ENGLISH}
    assert json.loads(run_main(monkeypatch, capsys, event))["decision"] == "block"


def test_main_ignores_subagent_stop(tmp_path, monkeypatch, capsys):
    path = write_transcript(tmp_path, [prompt("直して"), reply(ENGLISH)])
    assert run_main(monkeypatch, capsys, {"hook_event_name": "SubagentStop", "transcript_path": path}) == ""


def test_main_ignores_missing_transcript(tmp_path, monkeypatch, capsys):
    event = {"hook_event_name": "Stop", "transcript_path": str(tmp_path / "none.jsonl")}
    assert run_main(monkeypatch, capsys, event) == ""
