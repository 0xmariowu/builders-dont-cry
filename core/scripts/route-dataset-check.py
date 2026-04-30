#!/usr/bin/env python3
import argparse
import json
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


def load_jsonl(path):
    records = []
    for line_number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        try:
            record = json.loads(line)
        except json.JSONDecodeError as exc:
            raise ValueError(f"{path}:{line_number}: invalid JSON: {exc}") from exc
        if not isinstance(record, dict):
            raise ValueError(f"{path}:{line_number}: record must be an object")
        if not isinstance(record.get("prompt"), str) or not record["prompt"].strip():
            raise ValueError(f"{path}:{line_number}: prompt must be a non-empty string")
        records.append((line_number, record))
    if not records:
        raise ValueError(f"{path}: no records")
    return records


def run_json(command):
    result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True, check=False)
    if result.returncode != 0:
        raise ValueError(f"{' '.join(command)} failed: {result.stderr.strip()}")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise ValueError(f"{' '.join(command)} returned invalid JSON: {result.stdout}") from exc


def check_intent(path, records):
    allowed_workflows = {
        "idea",
        "plan",
        "execute",
        "verify",
        "ship",
        "handoff",
        "pickup",
        "watch-pr",
        "health",
        "discussion",
    }
    for line_number, record in records:
        workflow = record.get("workflow")
        if workflow not in allowed_workflows:
            raise ValueError(f"{path}:{line_number}: invalid workflow: {workflow!r}")
        actual = run_json([str(ROOT / "core/scripts/route-intent.sh"), record["prompt"]])
        if actual.get("workflow") != workflow:
            raise ValueError(
                f"{path}:{line_number}: workflow mismatch: expected {workflow}, got {actual.get('workflow')}"
            )
        if "use_bdc" in record and actual.get("use_bdc") != record["use_bdc"]:
            raise ValueError(
                f"{path}:{line_number}: use_bdc mismatch: expected {record['use_bdc']}, got {actual.get('use_bdc')}"
            )


def check_skill_hint(path, records):
    for line_number, record in records:
        expected_skills = sorted(record.get("skills", []))
        if not all(isinstance(item, str) for item in expected_skills):
            raise ValueError(f"{path}:{line_number}: skills must be strings")
        actual = run_json([str(ROOT / "core/scripts/skill-trigger-hint.sh"), record["prompt"]])
        if sorted(actual.get("skills", [])) != expected_skills:
            raise ValueError(
                f"{path}:{line_number}: skills mismatch: expected {expected_skills}, got {actual.get('skills')}"
            )
        if "workflow" in record and actual.get("workflow") != record["workflow"]:
            raise ValueError(
                f"{path}:{line_number}: workflow mismatch: expected {record['workflow']}, got {actual.get('workflow')}"
            )


def main():
    parser = argparse.ArgumentParser(description="Validate deterministic routing fixtures.")
    parser.add_argument("--intent", action="append", default=[])
    parser.add_argument("--use-bdc", action="append", default=[])
    parser.add_argument("--skill-hint", action="append", default=[])
    args = parser.parse_args()

    intent_files = args.intent or [str(ROOT / "tests/fixtures/routing/intents.jsonl")]
    use_bdc_files = args.use_bdc or [str(ROOT / "tests/fixtures/routing/use-bdc.jsonl")]
    skill_hint_files = args.skill_hint or [str(ROOT / "tests/fixtures/routing/skill-trigger-hints.jsonl")]

    files = 0
    cases = 0
    for item in intent_files:
        path = Path(item)
        records = load_jsonl(path)
        check_intent(path, records)
        files += 1
        cases += len(records)
    for item in use_bdc_files:
        path = Path(item)
        records = load_jsonl(path)
        check_intent(path, records)
        files += 1
        cases += len(records)
    for item in skill_hint_files:
        path = Path(item)
        records = load_jsonl(path)
        check_skill_hint(path, records)
        files += 1
        cases += len(records)

    print(f"route-dataset-check: ok files={files} cases={cases}")


if __name__ == "__main__":
    try:
        main()
    except ValueError as exc:
        print(f"route-dataset-check: {exc}", file=sys.stderr)
        sys.exit(1)
