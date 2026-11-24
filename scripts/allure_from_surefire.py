#!/usr/bin/env python3
"""Turn Surefire and Failsafe XML into Allure 2 results and a summary."""

import json
import sys
import uuid
import xml.etree.ElementTree as ET
from pathlib import Path


def local_name(tag):
    return tag.rsplit("}", 1)[-1]


def text_of(node, limit):
    raw = node.text or ""
    raw = raw.strip()
    if len(raw) > limit:
        return raw[:limit] + "..."
    return raw


def attr(node, name, default=""):
    return node.attrib.get(name, default)


def load_props(path):
    props = {}
    if not path.is_file():
        return props
    for line in path.read_text(errors="replace").splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        props[key.strip()] = value.strip()
    return props


def parse_suite(path):
    try:
        root = ET.parse(path).getroot()
    except ET.ParseError as exc:
        return [], "unreadable {}: {}".format(path.name, exc)
    cases = []
    for node in root.iter():
        if local_name(node.tag) != "testcase":
            continue
        status = "passed"
        message = ""
        trace = ""
        for child in list(node):
            kind = local_name(child.tag)
            if kind == "failure":
                status = "failed"
                message = attr(child, "message") or text_of(child, 500)
                trace = text_of(child, 4000)
            elif kind == "error" and status == "passed":
                status = "broken"
                message = attr(child, "message") or text_of(child, 500)
                trace = text_of(child, 4000)
            elif kind == "skipped" and status == "passed":
                status = "skipped"
                message = attr(child, "message") or "skipped"
        classname = attr(node, "classname") or attr(node, "classname", "unknown")
        name = attr(node, "name") or "unknown"
        try:
            seconds = float(attr(node, "time", "0") or 0)
        except ValueError:
            seconds = 0
        cases.append({
            "classname": classname,
            "name": name,
            "status": status,
            "message": message,
            "trace": trace,
            "duration_ms": int(seconds * 1000),
        })
    return cases, ""


def main():
    if len(sys.argv) != 3:
        print("usage: allure_from_surefire.py COMBO_DIR ALLURE_DIR", file=sys.stderr)
        return 2
    combo = Path(sys.argv[1])
    out = Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)

    meta = load_props(combo / "combo.properties")
    project = meta.get("project_label", meta.get("project_id", "Hive"))
    os_name = meta.get("os_label", meta.get("os_id", "os"))
    ip = meta.get("cluster_ip", "")
    # build-exit-code is written by every build (Hive, Pinot, HBase, Airflow).
    # maven-exit-code is still read for runs made before it existed.
    exit_file = combo / "build-exit-code"
    if not exit_file.is_file():
        exit_file = combo / "maven-exit-code"
    maven_exit = exit_file.read_text().strip() if exit_file.is_file() else ""

    xml_files = list(combo.rglob("TEST-*.xml"))
    total = passed = failed = errors = skipped = 0
    notes = []
    failed_names = []

    for xml in xml_files:
        cases, problem = parse_suite(xml)
        if problem:
            notes.append(problem)
            continue
        for case in cases:
            total += 1
            status = case["status"]
            if status == "passed":
                passed += 1
            elif status == "failed":
                failed += 1
            elif status == "broken":
                errors += 1
            elif status == "skipped":
                skipped += 1
            full = "{}.{}".format(case["classname"], case["name"])
            if status in ("failed", "broken"):
                failed_names.append("{} {}".format(status.upper(), full))
            result = {
                "uuid": str(uuid.uuid4()),
                "historyId": full,
                "name": case["name"],
                "fullName": full,
                "status": status,
                "stage": "finished",
                "start": 0,
                "stop": case["duration_ms"],
                "labels": [
                    {"name": "parentSuite", "value": project},
                    {"name": "suite", "value": os_name},
                    {"name": "subSuite", "value": case["classname"]},
                    {"name": "package", "value": case["classname"]},
                    {"name": "testClass", "value": case["classname"]},
                    {"name": "framework", "value": "junit"},
                    {"name": "host", "value": ip or "unspecified"},
                ],
                "links": [],
                "parameters": [
                    {"name": "clusterIp", "value": ip},
                    {"name": "os", "value": os_name},
                    {"name": "project", "value": project},
                ],
                "steps": [],
                "attachments": [],
            }
            if status != "passed":
                result["statusDetails"] = {
                    "message": case["message"][:500],
                    "trace": case["trace"],
                }
            (out / "{}-result.json".format(result["uuid"])).write_text(
                json.dumps(result), encoding="utf-8"
            )

    modules = []
    log = combo / "maven-build.log"
    if log.is_file():
        for line in log.read_text(errors="replace").splitlines():
            if " FAILURE [" in line and line.startswith("[INFO] "):
                name = line[7:].split(" FAILURE [", 1)[0].strip(" .")
                if name:
                    modules.append(name)

    if maven_exit == "":
        result_name = "BUILD_NOT_RUN"
        reason = "build did not run"
    elif not xml_files:
        result_name = "BUILD_FAILED" if maven_exit != "0" else "NO_TEST_REPORTS"
        reason = "build exit {} and no test XML report was produced".format(maven_exit or "unknown")
    elif maven_exit != "0":
        result_name = "BUILD_FAILED"
        reason = "build exit {}".format(maven_exit)
    elif failed or errors:
        result_name = "TESTS_FAILED"
        reason = "{} test(s) failed or errored".format(failed + errors)
    elif total == 0:
        result_name = "NO_TEST_REPORTS"
        reason = "XML files were found but they contained no test cases"
    else:
        result_name = "PASSED"
        reason = ""

    if modules:
        reason = (reason + "; " if reason else "") + "failed modules: " + ", ".join(modules[:12])
    if notes:
        reason = (reason + "; " if reason else "") + "; ".join(notes[:5])

    summary = [
        "result={}".format(result_name),
        "reason={}".format(reason),
        "maven_exit_code={}".format(maven_exit or "unknown"),
        "tests_total={}".format(total),
        "tests_passed={}".format(passed),
        "tests_failed={}".format(failed),
        "tests_errors={}".format(errors),
        "tests_skipped={}".format(skipped),
        "report_files={}".format(len(xml_files)),
        "project={}".format(project),
        "os={}".format(os_name),
        "cluster_ip={}".format(ip),
    ]
    (combo / "summary.properties").write_text("\n".join(summary) + "\n", encoding="utf-8")
    (combo / "failed-tests.txt").write_text("\n".join(failed_names) + ("\n" if failed_names else ""), encoding="utf-8")

    print("---- {} on {} ({}) ----".format(project, os_name, ip or "no ip"))
    for line in summary:
        print(line)
    if failed_names:
        print("Failed tests (first 30 of {}):".format(len(failed_names)))
        for line in failed_names[:30]:
            print("  " + line)
    return 0 if result_name == "PASSED" else 1


if __name__ == "__main__":
    sys.exit(main())
