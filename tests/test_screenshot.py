"""Exercise Pond capture without reading the desktop or using the real clipboard."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "config/hypr/screenshot.sh"


class ScreenshotTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.config = self.tmp / "pond-interface/capture.json"
        self.config.parent.mkdir()
        (self.tmp / "bin").mkdir()
        self.clipboard = self.tmp / "clipboard"
        self.ipc = self.tmp / "ipc"
        self.env = dict(os.environ, PATH=f"{self.tmp / 'bin'}:{os.environ['PATH']}",
                        XDG_PICTURES_DIR=str(self.tmp / "My Pictures"),
                        XDG_CONFIG_HOME=str(self.tmp), XDG_STATE_HOME=str(self.tmp))
        self.stub("slurp", 'echo "0,0 80x60"')
        self.stub("grim", 'printf screenshot > "${!#}"')
        self.stub("wl-copy", 'cat > clipboard')
        self.stub("qs", r'printf "%s\n" "$@" > ipc')
        self.stub("notify-send", 'exit 0')
        self.stub("satty", '''
            [[ "$1" == --filename && "$3" == --output-filename ]]
            [[ " $* " == *" --actions-on-enter save-to-file,exit "* ]]
            cat "$2" > "$4"
            printf edited >> "$4"
        ''')

    def stub(self, name, body):
        program = self.tmp / "bin" / name
        program.write_text("#!/bin/bash\nset -eu\n" + body + "\n")
        program.chmod(0o700)

    def run_capture(self, *args):
        self.ipc.unlink(missing_ok=True)
        subprocess.run([SCRIPT, *args], env=self.env, cwd=self.tmp, check=True, timeout=5)
        if not self.ipc.exists():
            return None
        command = self.ipc.read_text().splitlines()
        self.assertEqual(command[:6], ["-c", "pond-hypr", "ipc", "call", "screenshot", "completed"])
        return Path(command[6]), command[7], command[8]

    def test_auto_copy_defaults_on_and_explicit_copy_still_works_when_off(self):
        first, original, copied = self.run_capture("region")
        self.assertEqual((original, copied, self.clipboard.read_bytes()), ("", "true", first.read_bytes()))
        self.config.write_text('{"autoCopy": false}')
        self.clipboard.write_text("keep")
        second, _, copied = self.run_capture("annotate-region")
        self.assertNotEqual(first, second)
        self.assertEqual((copied, self.clipboard.read_text()), ("false", "keep"))
        self.assertIsNone(self.run_capture("copy", second))
        self.assertEqual(self.clipboard.read_bytes(), second.read_bytes())

    def test_edit_saves_a_version_and_cancel_does_nothing(self):
        source = self.tmp / "original #1.png"
        source.write_text("original")
        saved, original, copied = self.run_capture("edit", source)
        self.assertEqual((original, copied), (str(source), "true"))
        self.assertEqual(source.read_text(), "original")
        self.assertEqual(saved.read_text(), "originaledited")
        self.assertEqual(self.clipboard.read_bytes(), saved.read_bytes())
        self.stub("satty", "exit 0")
        self.clipboard.write_text("keep")
        self.assertIsNone(self.run_capture("edit", source))
        self.assertEqual(self.clipboard.read_text(), "keep")
        self.assertEqual(list(saved.parent.iterdir()), [saved])

    def test_clipboard_failure_still_reports_saved_file(self):
        self.stub("wl-copy", "exit 1")
        path, _, copied = self.run_capture("full")
        self.assertTrue(path.exists())
        self.assertEqual(copied, "false")

    @unittest.skipUnless(shutil.which("qs"), "Quickshell required")
    def test_history_across_restarts_and_late_edits(self):
        (self.tmp / "screenshot").symlink_to(ROOT / "shell/screenshot")
        history = self.config.with_name("screenshots.json")
        harness = self.tmp / "shell.qml"
        env = dict(self.env, QT_QPA_PLATFORM="offscreen")
        env.pop("WAYLAND_DISPLAY", None)
        # Run the real singleton twice, with the state directory confined to this test.
        harness.write_text('''
            import QtQuick
            import Quickshell
            import "screenshot" as Screenshot
            ShellRoot {
              Timer {
                interval: 10; running: true
                onTriggered: {
                  const state = Screenshot.State;
                  if (Quickshell.env("RESTORE") === "yes") {
                    if (state.paths.join(",") !== "/b.png,/edited.png" || state.peekOutput || state.copiedPath)
                      return Qt.exit(1);
                    state.clear();
                    state.receive("/late.png", "test", "/b.png", true);
                  } else {
                    state.receive("/a.png", "test", "", false);
                    state.receive("/b.png", "test", "", true);
                    state.receive("/edited.png", "test", "/a.png", false);
                    state.receive("/c.png", "test", "", false);
                    state.dismiss("/c.png");
                  }
                  finish.start();
                }
              }
              Timer { id: finish; interval: 100; onTriggered: Qt.quit() }
            }
        ''')
        for restore, expected in [("no", ["/b.png", "/edited.png"]), ("yes", [])]:
            subprocess.run([shutil.which("qs"), "-p", harness], check=True, timeout=5,
                           env=dict(env, RESTORE=restore), capture_output=True)
            self.assertEqual(json.loads(history.read_text()), expected)


if __name__ == "__main__":
    unittest.main()
