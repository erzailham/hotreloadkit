from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest


LAUNCHER = Path(__file__).resolve().parents[2] / "hotreloadkit"


def load_launcher_module():
    loader = SourceFileLoader("hotreloadkit_cli", str(LAUNCHER))
    spec = spec_from_loader("hotreloadkit_cli", loader)
    module = module_from_spec(spec)
    loader.exec_module(module)
    return module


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

    def test_version_flag(self):
        result = self.cli("--version")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "hotreloadkit 1.0.0")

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

    def test_uninstall_lists_projects_when_it_needs_a_selection(self):
        projects = [self.root / name for name in ("Demo.xcodeproj", "Other.xcodeproj")]
        for project in projects:
            project.mkdir()
        result = subprocess.run(
            [LAUNCHER, "uninstall"], cwd=self.root, stdin=subprocess.DEVNULL,
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode, 2)
        self.assertIn("--project", result.stderr)
        for project in projects:
            self.assertIn(project.name, result.stderr)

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

    def test_xcode_prepare_uses_cached_engine_and_writes_support_version(self):
        cli = load_launcher_module()
        self.state.mkdir(parents=True)
        archs = ["arm64"]
        xcode_id = "16E140-18.4"
        cache_key = cli.engine_cache_key(cli.engine_fingerprint(), archs, xcode_id)
        cached = self.state / f"InjectionLite-{cli.RELEASE}-{cache_key}.dylib"
        cached.write_bytes(b"cached-engine-binary")

        # Create an old dead session to confirm prepare_xcode prunes stale sessions.
        old_sessions = []
        for idx in range(12):
            session_dir = self.state / f"session-old-{idx:02d}"
            session_dir.mkdir()
            (session_dir / "session.json").write_text(json.dumps(self.metadata() | {
                "process_identity": "previous process",
            }))
            ts = 1_700_000_000 + idx
            os.utime(session_dir, (ts, ts))
            old_sessions.append(session_dir)

        build_dir = self.root / "DerivedData/App/Build/Products"
        target_build_dir = build_dir / "Debug-iphonesimulator"
        env = {
            "PATH": os.environ["PATH"],
            "PLATFORM_NAME": "iphonesimulator",
            "HOTRELOADKIT_ENABLED": "YES",
            "OTHER_LDFLAGS": "-Xlinker -interposable",
            "EMIT_FRONTEND_COMMAND_LINES": "YES",
            "ENABLE_DEBUG_DYLIB": "NO",
            "COMPILATION_CACHE_ENABLE_CACHING": "NO",
            "SWIFT_ENABLE_BATCH_MODE": "NO",
            "ENABLE_USER_SCRIPT_SANDBOXING": "NO",
            "ARCHS": "arm64",
            "XCODE_PRODUCT_BUILD_VERSION": "16E140",
            "SDK_VERSION": "18.4",
            "BUILD_DIR": str(build_dir),
            "TARGET_BUILD_DIR": str(target_build_dir),
            "UNLOCALIZED_RESOURCES_FOLDER_PATH": "Demo.app",
        }
        result = subprocess.run(
            [LAUNCHER, "xcode-prepare", "--validate-settings", "--source", self.source.parent],
            cwd=self.root, env=env, text=True, capture_output=True,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

        config_path = target_build_dir / "Demo.app" / "HotReloadKit.json"
        config = json.loads(config_path.read_text())
        self.assertEqual(config["engine"], str(cached))
        self.assertEqual(config["supportVersion"], cli.VERSION)
        self.assertEqual(config["sourceRoots"], [str(self.source.parent)])
        self.assertFalse(old_sessions[0].exists())
        self.assertFalse(old_sessions[1].exists())
        self.assertTrue(old_sessions[-1].exists())

    def test_prepare_xcode_env_preserves_proxy_and_filters_build_vars(self):
        cli = load_launcher_module()
        env = cli.prepare_xcode_env({
            "PATH": "/usr/bin",
            "HTTPS_PROXY": "http://proxy.internal:8080",
            "NO_PROXY": "localhost",
            "SSL_CERT_FILE": "/etc/ssl/cert.pem",
            "SDKROOT": "/Applications/Xcode.app/.../iPhoneSimulator.sdk",
            "TARGET_BUILD_DIR": "/tmp/build",
        })
        self.assertEqual(env["HTTPS_PROXY"], "http://proxy.internal:8080")
        self.assertEqual(env["NO_PROXY"], "localhost")
        self.assertEqual(env["SSL_CERT_FILE"], "/etc/ssl/cert.pem")
        self.assertNotIn("SDKROOT", env)
        self.assertNotIn("TARGET_BUILD_DIR", env)

    def test_simulator_archs_respects_xcode_archs_and_falls_back(self):
        cli = load_launcher_module()
        self.assertEqual(cli.simulator_archs({"ARCHS": "x86_64"}), ["x86_64"])
        self.assertEqual(cli.simulator_archs({"ARCHS": "x86_64 arm64 invalid"}), ["arm64", "x86_64"])
        self.assertIn(cli.simulator_archs({})[0], ("arm64", "x86_64"))

    def test_prune_sessions_preserves_current_live_and_recent(self):
        cli = load_launcher_module()
        self.state.mkdir(parents=True)
        current = self.state / "session-current"
        live = self.state / "session-live"
        dead_old = self.state / "session-dead-old"
        recent_one = self.state / "session-recent-1"
        recent_two = self.state / "session-recent-2"

        for idx, folder in enumerate((current, live, dead_old, recent_one, recent_two)):
            folder.mkdir()
            meta = self.metadata()
            if folder is not live:
                meta["process_identity"] = "stale process"
            (folder / "session.json").write_text(json.dumps(meta))
            ts = 1_700_000_000 + idx * 10
            os.utime(folder, (ts, ts))
        (self.state / "current").write_text(current.name + "\n")

        cli.prune_sessions(self.state, keep=2)
        self.assertTrue(current.exists())
        self.assertTrue(live.exists())
        self.assertTrue(recent_one.exists())
        self.assertTrue(recent_two.exists())
        self.assertFalse(dead_old.exists())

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

    def test_wait_fails_fast_when_session_stopped_and_reads_existing_events_first(self):
        self.create_session()
        metadata = self.metadata() | {"process_identity": "a previous process"}
        self.write_metadata(metadata)

        started = time.monotonic()
        self.json_result(2, "stopped", "wait", str(self.source), "--timeout", "10")
        elapsed = time.monotonic() - started
        self.assertLess(elapsed, 3.0)

        plain = self.cli("wait", str(self.source), "--timeout", "10")
        self.assertEqual(plain.returncode, 2)
        self.assertIn("stopped", plain.stderr.lower())

        # If a matching event was logged before exit, wait still returns it.
        mtime = self.source.stat().st_mtime_ns
        reloaded = {"source": str(self.source), "source_mtime_ns": mtime, "stage": "reloaded"}
        self.write_events(reloaded)
        self.assertEqual(self.json_result(0, "reloaded", "wait", str(self.source), "--timeout", "0")["event"], reloaded)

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

    def test_wait_json_and_plain_report_setup_problems(self):
        self.json_result(2, "no_session", "wait", str(self.source))
        self.create_session()
        self.write_metadata(self.metadata())

        unwatched = self.root / "Other.swift"
        unwatched.touch()
        self.json_result(2, "unwatched", "wait", str(unwatched), "--timeout", "0")
        plain = self.cli("wait", str(unwatched), "--timeout", "0")
        self.assertEqual(plain.returncode, 2)
        self.assertIn("does not watch", plain.stderr)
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

        # Add a newer stopped session with the same bundle/simulator as self.session
        # to verify live sessions win over newer stopped ones.
        newer_stopped = self.state / "session-newer-stopped"
        newer_stopped.mkdir()
        (newer_stopped / "session.json").write_text(json.dumps(metadata | {
            "process_identity": "previous process",
        }))
        (newer_stopped / "events.jsonl").touch()
        future = time.time() + 60
        os.utime(newer_stopped / "session.json", (future, future))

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
