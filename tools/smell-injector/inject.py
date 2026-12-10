#: Usage: python tools/smell-injector/inject.py   (shortcut: inject; it also re-runs collect)
#: Smell-injection experiment, step 5: the LLM rewrites the picked method so it has the picked
#: smell family, then the result is checked and saved as a patch.
#:   input : runs/<sut>/experiments/<sha>.target.json (pick), the method source (detect/collect),
#:           tools/smell-checker/generalized_templates.json
#:   output: the edited SUT file, runs/<sut>/experiments/<sha>.patch and <sha>.inject.json
#:
#: Checks: the edit must be inside the picked method, and the SUT must compile
#: (SUT_BUILD_CMD). A failed check goes back to the LLM, up to INJECT_TRIES times (default 3).
#: Needs in .env: LLM_API_KEY, LLM_ENDPOINT (optional LLM_MODEL, default gpt-5) — the smell
#: checker's settings. INJECT_TEMPERATURE (default 0; dropped if the model refuses it).
#:
#: Exit codes: 0 injected · 1 error (SUT left clean) · 2 not applicable → pick --reroll
import difflib
import json
import os
import re
import shlex
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts" / "experiments"))
import xlib as x  # noqa: E402

x.maybe_help(__file__)

import openai  # noqa: E402
from dotenv import load_dotenv  # noqa: E402

load_dotenv(x.ROOT / ".env") if (x.ROOT / ".env").is_file() else load_dotenv()

TRIES = int(os.environ.get("INJECT_TRIES", "3"))
LLM_MODEL = os.environ.get("LLM_MODEL", "gpt-5")
TEMPERATURE = os.environ.get("INJECT_TEMPERATURE", "0")

detail_path = x.open_detail_log("inject")
sut = x.need_sut()
full_sha, short = x.sut_head()
target_path = x.exp_file(short, ".target.json")
t = x.read_json(target_path)
if not t:
    x.fail(f"no {x.rel(target_path)} — run pick first.")
x.log_head(f"inject · {short} · {t['family_id']} → {t['method_id']} · {LLM_MODEL}")
if not x.sut_is_clean():
    x.fail("the SUT has modified files — inject starts from the clean commit "
           "(git -C \"$SUT_GIT_DIR\" checkout -- . first).")

java_path = sut / t["file"]
if not java_path.is_file():
    x.fail(f"source file not found: {t['file']}")

# --- the method's source: the pruned class view collect wrote for the smell checker ---
targets = x.read_json(x.DETECT_DIR / "applicability-targets.json") or {}
context = None
for f, info in targets.items():
    if x.rel_to_sut(f) == t["file"]:
        context = (info.get("method_sources") or {}).get(t["method_id"])
if not context:
    x.fail(f"no source for {t['method_id']} in {x.rel(x.DETECT_DIR / 'applicability-targets.json')} "
           "— run detect on this commit first.")

raw = java_path.read_bytes().decode("utf-8")
CRLF = "\r\n" in raw
original_text = raw.replace("\r\n", "\n")


def locate_method(text, snippet, method_id, file_class):
    """(start, end) of the method in the file: the longest tail of the collected snippet,
    starting at a line that names the member, that occurs exactly once in the file."""
    name = x.member_name(method_id) or file_class
    lines = snippet.replace("\r\n", "\n").rstrip("\n").split("\n")
    for i, line in enumerate(lines):
        if re.search(r"\b" + re.escape(name) + r"\s*\(", line):
            tail = "\n".join(lines[i:])
            if text.count(tail) == 1:
                start = text.index(tail)
                return start, start + len(tail)
    return None


span = locate_method(original_text, context, t["method_id"], Path(t["file"]).stem)
if span:
    method_src = original_text[span[0]:span[1]]
    x.log_info(f"method  : lines {original_text[:span[0]].count(chr(10)) + 1}-"
               f"{original_text[:span[1]].count(chr(10)) + 1} of {Path(t['file']).name}")
else:
    method_src = context
    x.log_warn("method not located exactly in the file — the scope check uses the collected source")

templates = {tt["family_id"]: tt for tt in x.load_templates()}
tmpl = templates.get(t["family_id"]) or x.fail(f"unknown family {t['family_id']}")
ex = tmpl.get("canonical_examples") or []
template_view = {
    "family_id": tmpl["family_id"],
    "root_cause": tmpl.get("root_cause", ""),
    "generalized_template": tmpl.get("generalized_template", ""),
    "type_and_flow_constraints": tmpl.get("type_and_flow_constraints", []),
    "matching_rules": tmpl.get("matching_rules", []),
    "negative_constraints": tmpl.get("negative_constraints", []),
    "signals": tmpl.get("signals", []),
    "example": ex[0][:1500] if ex else "",
}

SYSTEM_MSG = (
    "You are a Java performance engineer who injects performance smells for a controlled "
    "experiment. You rewrite ONE method so it contains the given smell family, keeping its "
    "observable behaviour (results, exceptions, side effects) the same, and you reply with JSON only."
)
PROMPT = """Inject the smell family below into the TARGET METHOD.

TARGET METHOD (member id: {method_id}) — its class context, the method is at the end:
```java
{context}
```

THE METHOD AS IT IS IN THE FILE (copy "original" from here):
```java
{method_src}
```

SMELL FAMILY:
{template}

Rules:
1. Change only the target method. Keep its signature, its behaviour and its results the same;
   only make it slower in the way the smell family describes (matching_rules / signals).
2. The code must compile: use only types, fields and methods visible in this class; write new
   JDK types fully qualified (java.util.ArrayList) — do NOT add imports.
3. "original" = one or more COMPLETE, CONSECUTIVE lines copied EXACTLY (same spaces) from the
   method above; "replacement" = the lines that replace them, with the same indentation.
   Keep the edit small.
4. If the family cannot be injected into this method without changing its behaviour, reply
   "applicable": false with the reason.

Reply with VALID JSON only:
{{"applicable": true or false, "reason": "one line", "original": "...", "replacement": "...",
  "explanation": "how the new code matches the family"}}
"""

client = openai.OpenAI(api_key=os.environ["LLM_API_KEY"],
                       base_url=os.environ["LLM_ENDPOINT"].replace("/chat/completions", ""))
_temperature = [TEMPERATURE]


def ask(messages):
    kwargs = {"model": LLM_MODEL, "messages": messages}
    if _temperature[0] not in ("", None):
        kwargs["temperature"] = float(_temperature[0])
    try:
        r = client.chat.completions.create(**kwargs)
    except openai.BadRequestError as e:
        if "temperature" in str(e).lower() and "temperature" in kwargs:
            x.detail(f"model refused temperature={_temperature[0]}: using its default")
            _temperature[0] = None
            kwargs.pop("temperature")
            r = client.chat.completions.create(**kwargs)
        else:
            raise
    return r.choices[0].message.content.strip()


def parse(answer):
    text = re.sub(r"^```(?:json)?\s*|\s*```$", "", answer.strip())
    try:
        return json.loads(text)
    except ValueError:
        m = re.search(r"\{.*\}", text, re.DOTALL)
        if m:
            try:
                return json.loads(m.group(0))
            except ValueError:
                pass
    return None


def build_cmd():
    tool = os.environ.get("SUT_BUILD_TOOL", "maven")
    win = os.name == "nt"
    if tool == "maven":
        exe = sut / ("mvnw.cmd" if win else "mvnw")
    elif tool == "gradle":
        exe = sut / ("gradlew.bat" if win else "gradlew")
    else:
        return None
    return [str(exe), *shlex.split(os.environ.get("SUT_BUILD_CMD", ""))]


def compile_sut():
    """(ok, error text) of the SUT build; the full output goes to inject.log."""
    cmd = build_cmd()
    if not cmd:
        return True, "no build tool configured — not compiled"
    env = dict(os.environ, MAVEN_OPTS=(os.environ.get("MAVEN_OPTS", "") + " -Dfile.encoding=UTF-8").strip())
    r = subprocess.run(cmd, cwd=sut, capture_output=True, text=True, encoding="utf-8",
                       errors="replace", env=env)
    out = (r.stdout or "") + (r.stderr or "")
    x.detail(f"$ {' '.join(cmd)}\n{out[-8000:]}")
    if r.returncode == 0:
        return True, ""
    errs = [l for l in out.splitlines() if "ERROR" in l or "error:" in l]
    return False, "\n".join(errs[:25]) or out[-2000:]


def write_source(text):
    java_path.write_bytes((text.replace("\n", "\r\n") if CRLF else text).encode("utf-8"))


def restore():
    write_source(original_text)


def finish(status, reason="", code=x.EXIT_OK, **extra):
    record = {
        "commit": full_sha, "method_id": t["method_id"], "family_id": t["family_id"],
        "model": LLM_MODEL, "temperature": _temperature[0], "status": status, "reason": reason,
        "tries": len(history), "history": history, "prompt": first_prompt,
        "injected_at": time.strftime("%Y-%m-%dT%H:%M:%S"), **extra,
    }
    x.write_json(x.exp_file(short, ".inject.json"), record)
    t["inject_status"] = {"status": status, "reason": reason}
    x.write_json(target_path, t)
    if status != "injected":
        restore()
    return code


first_prompt = PROMPT.format(method_id=t["method_id"], context=context, method_src=method_src,
                             template=json.dumps(template_view, indent=2))
messages = [{"role": "system", "content": SYSTEM_MSG}, {"role": "user", "content": first_prompt}]
history = []


def main():
    for attempt in range(1, TRIES + 1):
        x.step_begin(f"[{attempt}/{TRIES}] LLM")
        try:
            answer = ask(messages)
        except Exception as e:  # network / API error: count as a try
            x.step_end("FAIL", 31, f"API error: {type(e).__name__}")
            x.detail(str(e))
            history.append({"try": attempt, "error": str(e)})
            time.sleep(5)
            continue
        x.detail(f"answer {attempt}:\n{answer}")
        messages.append({"role": "assistant", "content": answer})
        reply = parse(answer)
        entry = {"try": attempt, "answer": answer}
        history.append(entry)

        if not isinstance(reply, dict):
            x.step_end("FAIL", 31, "not valid JSON")
            feedback = "Your answer was not valid JSON. Reply with the JSON object only."
        elif reply.get("applicable") is False:
            x.step_end("not applicable", 33)
            reason = str(reply.get("reason", ""))
            x.log_warn(f"not applicable: {reason} → run pick --reroll")
            return finish("not_applicable", reason, x.EXIT_NOT_APPLICABLE)
        else:
            orig = str(reply.get("original", "")).replace("\r\n", "\n").strip("\n")
            repl = str(reply.get("replacement", "")).replace("\r\n", "\n").strip("\n")
            x.step_end("ok", 32, "mutated")
            feedback = None
            n = original_text.count(orig) if orig else 0
            if not orig or orig == repl:
                feedback = "\"original\" is empty or equal to \"replacement\": nothing changes."
            elif n != 1:
                feedback = (f"\"original\" occurs {n} times in the file; it must be copied exactly "
                            "from the method and occur once (add a neighbouring line).")
            else:
                pos = original_text.index(orig)
                inside = (span is None and orig in method_src) or \
                         (span is not None and span[0] <= pos and pos + len(orig) <= span[1])
                if not inside:
                    feedback = "\"original\" is outside the target method; change only that method."
            if feedback is None:
                new_text = original_text[:pos] + repl + original_text[pos + len(orig):]
                write_source(new_text)
                x.step_begin("compile")
                ok, errors = compile_sut()
                if ok:
                    x.step_end("ok", 32)
                    diff = list(difflib.unified_diff(original_text.splitlines(), new_text.splitlines(), lineterm=""))
                    plus = sum(1 for l in diff if l.startswith("+") and not l.startswith("+++"))
                    minus = sum(1 for l in diff if l.startswith("-") and not l.startswith("---"))
                    x.log_ok(f"scope: only {x.member_name(t['method_id']) or 'the method'} changed (+{plus} −{minus})")
                    # Raw bytes: a stripped or newline-translated patch would not apply again.
                    patch = subprocess.run(["git", "-C", str(sut), "diff", "--", t["file"]],
                                           capture_output=True, check=True).stdout
                    patch_path = x.exp_file(short, ".patch")
                    patch_path.parent.mkdir(parents=True, exist_ok=True)
                    patch_path.write_bytes(patch)
                    entry["compiled"] = True
                    code = finish("injected", str(reply.get("explanation") or reply.get("reason") or ""),
                                  x.EXIT_OK, lines_added=plus, lines_removed=minus)
                    x.log_ok(f"saved → {x.rel(patch_path)}, {x.rel(x.exp_file(short, '.inject.json'))}")
                    x.log_info("next: METHOD='" + t["method_id"] + "' smells → genbench \"$SUT_GIT_DIR/"
                               + t["file"] + "\" '" + t["method_id"] + "' → record injected")
                    return code
                x.step_end("FAIL", 31, (errors.splitlines() or ["compile error"])[0][:90])
                entry["compiled"] = False
                restore()
                feedback = f"The code does not compile:\n{errors}\nFix it; same JSON format."
            entry["feedback"] = feedback
        if attempt < TRIES:
            messages.append({"role": "user", "content": feedback})
    x.log_err(f"no valid injection after {TRIES} tries — details: {x.rel(detail_path)} "
              "(pick --reroll, or edit by hand and save the patch)")
    return finish("failed", "no valid injection after the tries", x.EXIT_ERROR)


try:
    sys.exit(main())
except KeyboardInterrupt:
    restore()
    x.fail("interrupted — the SUT file was restored")
