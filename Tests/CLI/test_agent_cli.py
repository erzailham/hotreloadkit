import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest


LAUNCHER = Path(__file__).resolve().parents[2] / "hotreloadkit"


class AgentCLITests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name).resolve()
        subprocess.run(["git", "init", "--quiet", self.root], check=True)
        self.source = self.root / "Sources" / "ContentView.swift"
        self.source.parent.mkdir()
        self.source.write_text("import SwiftUI\n")
        self.state = self.root / ".build" / "hotreloadkit"
        self.session = self.state / "session-fixture"
        self.log = self.session / "events.jsonl"

    def cli(self, *args):
        return subprocess.run([LAUNCHER, *args], cwd=self.root, text=True, capture_output=True)

    def test_installer_lists_projects_when_it_needs_a_selection(self):
        projects = [self.root / name for name in ("Demo.xcodeproj", "Other.xcodeproj")]
        for project in projects:
            project.mkdir()
        result = subprocess.run(
            [LAUNCHER, "xcode-install"], cwd=self.root, stdin=subprocess.DEVNULL,
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode, 2)
        self.assertIn("--project", result.stderr)
        for project in projects:
            self.assertIn(project.name, result.stderr)
            self.assertEqual(list(project.iterdir()), [])

    def test_installed_launcher_finds_session_from_subdirectory_without_git(self):
        with tempfile.TemporaryDirectory() as scratch:
            project = Path(scratch).resolve()
            source = project / "Sources"
            source.mkdir()
            launcher = project / "MyApp.xcodeproj/HotReloadKit/Support/hotreloadkit"
            launcher.parent.mkdir(parents=True)
            shutil.copy2(LAUNCHER, launcher)

            state = project / ".build/hotreloadkit"
            session = state / "session-test"
            session.mkdir(parents=True)
            (state / "current").write_text(session.name + "\n")
            (session / "session.json").write_text(json.dumps(self.metadata()))
            (session / "events.jsonl").touch()

            result = subprocess.run(
                [launcher, "status", "--json"], cwd=source, text=True, capture_output=True,
                env=os.environ | {"GIT_CEILING_DIRECTORIES": str(project.parent)},
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(json.loads(result.stdout)["session_id"], session.name)

    def test_xcode_prepare_reports_effective_setting_conflicts_before_building(self):
        settings = {
            "PLATFORM_NAME": "iphonesimulator",
            "HOTRELOADKIT_ENABLED": "NO",
            "OTHER_LDFLAGS": "-framework Foundation",
            "EMIT_FRONTEND_COMMAND_LINES": "YES",
            "ENABLE_DEBUG_DYLIB": "NO",
            "COMPILATION_CACHE_ENABLE_CACHING": "NO",
            "SWIFT_ENABLE_BATCH_MODE": "NO",
            "ENABLE_USER_SCRIPT_SANDBOXING": "NO",
        }
        result = subprocess.run(
            [LAUNCHER, "xcode-prepare", "--validate-settings", "--source", self.source.parent],
            cwd=self.root, env=settings | {"PATH": os.environ["PATH"]}, text=True, capture_output=True,
        )
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("HOTRELOADKIT_ENABLED is NO (requires YES)", result.stderr)
        self.assertIn("OTHER_LDFLAGS is -framework Foundation (requires -Xlinker -interposable)", result.stderr)
        self.assertFalse(self.state.exists())

    def json_result(self, code, status, *args):
        result = self.cli(*args, "--json")
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        data = json.loads(result.stdout)
        self.assertEqual(data["schema_version"], 1)
        self.assertEqual(data["status"], status)
        return data

    def create_session(self):
        self.session.mkdir(parents=True)
        self.log.touch()
        (self.state / "current").write_text(self.session.name + "\n")

    def metadata(self):
        pid = os.getpid()
        identity = subprocess.check_output(
            ["/bin/ps", "-ww", "-p", str(pid), "-o", "lstart=", "-o", "comm="],
            env=os.environ | {"LC_ALL": "C"}, text=True,
        ).strip()
        return {
            "bundle_id": "dev.hotreloadkit.Test",
            "simulator_udid": "00000000-0000-0000-0000-000000000001",
            "pid": pid,
            "process_identity": identity,
            "source_roots": [str(self.source.parent)],
        }

    def write_metadata(self, metadata):
        (self.session / "session.json").write_text(json.dumps(metadata))

    def write_events(self, *events):
        self.log.write_text("".join(json.dumps(event) + "\n" for event in events))

    def test_status_reports_missing_legacy_ready_and_stopped_sessions(self):
        self.json_result(2, "no_session", "status")
        self.create_session()
        self.assertEqual(self.json_result(2, "unknown", "status")["session_id"], self.session.name)

        metadata = self.metadata()
        self.write_metadata(metadata)
        ready = self.json_result(0, "ready", "status")
        for key in ("pid", "simulator_udid", "bundle_id", "source_roots"):
            self.assertEqual(ready[key], metadata[key])
        self.assertEqual(ready["event_log"], str(self.log))

        metadata["process_identity"] = "a previous process"
        self.write_metadata(metadata)
        self.json_result(2, "stopped", "status")

    def test_wait_json_requires_matching_file_and_modification_time(self):
        self.create_session()
        mtime = self.source.stat().st_mtime_ns
        current = {"source": str(self.source), "source_mtime_ns": mtime, "stage": "reloaded"}
        args = ("wait", str(self.source), "--timeout", "0")
        self.write_events(
            current | {"source_mtime_ns": mtime - 1},
            current | {"source_mtime_ns": mtime + 1},
            current | {"source": str(self.root / "Other.swift")},
        )
        self.json_result(2, "timeout", *args)

        self.write_events(current)
        self.assertEqual(self.json_result(0, "reloaded", *args)["event"], current)

        failure = current | {"stage": "failed", "diagnostics": "ContentView.swift:4: error: example"}
        self.write_events(failure)
        self.assertEqual(self.json_result(1, "failed", *args)["event"], failure)
        plain = self.cli(*args)
        self.assertEqual((plain.returncode, plain.stdout, plain.stderr.strip()), (1, "", failure["diagnostics"]))

        newer = current | {"source_mtime_ns": mtime + 1}
        self.write_events(newer)
        plain = self.cli(*args)
        self.assertEqual(plain.returncode, 0, plain.stderr)
        self.assertEqual(json.loads(plain.stdout), newer)

    def test_xcode_session_reports_ready_only_for_the_current_app(self):
        self.create_session()
        metadata = self.metadata()
        identity = metadata.pop("process_identity")
        metadata.update(executable=identity[24:].strip(), started_at=time.time())
        self.write_metadata(metadata)
        self.json_result(2, "starting", "status")

        self.write_events({"stage": "watching"}, {"stage": "ready", "pid": metadata["pid"]})
        self.json_result(0, "ready", "status")

        metadata["started_at"] -= 86400
        self.write_metadata(metadata)
        self.json_result(2, "stopped", "status")

    def test_wait_json_reports_setup_problems(self):
        self.json_result(2, "no_session", "wait", str(self.source))
        self.create_session()
        self.write_metadata(self.metadata())

        unwatched = self.root / "Other.swift"
        unwatched.touch()
        self.json_result(2, "unwatched", "wait", str(unwatched), "--timeout", "0")
        self.json_result(2, "error", "wait", "Missing.swift")
        self.json_result(2, "error", "wait", str(self.source), "--timeout", "nan")

    def test_selectors_keep_diagnostics_on_the_intended_app(self):
        self.create_session()
        metadata = self.metadata()
        self.write_metadata(metadata)
        event = {
            "source": str(self.source),
            "source_mtime_ns": self.source.stat().st_mtime_ns,
            "stage": "failed",
            "diagnostics": "Expected a Swift expression.",
        }
        self.write_events(event)

        other = self.state / "session-other"
        other.mkdir()
        (other / "session.json").write_text(json.dumps(metadata | {
            "bundle_id": "dev.hotreloadkit.Other",
            "simulator_udid": "00000000-0000-0000-0000-000000000002",
        }))
        (other / "events.jsonl").touch()
        (self.state / "current").write_text(other.name)

        selectors = ("--bundle-id", metadata["bundle_id"], "--simulator", metadata["simulator_udid"])
        self.assertEqual(self.json_result(0, "ready", "status")["session_id"], other.name)
        ready = self.json_result(0, "ready", "status", *selectors)
        self.assertEqual(ready["session_id"], self.session.name)
        failure = self.json_result(1, "failed", "doctor", str(self.source), *selectors)
        self.assertEqual(failure["event"], event)
        matched = self.json_result(1, "failed", "wait", str(self.source), "--session", self.session.name)
        self.assertEqual(matched["session_id"], self.session.name)
        self.json_result(2, "no_session", "status", "--session", "../outside")

        unwatched = self.root / "Other.swift"
        unwatched.touch()
        self.json_result(2, "unwatched", "doctor", str(unwatched), *selectors)
