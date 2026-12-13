pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root
  property var cards: []
  // Keep one shared history across sidebar reveals and monitor changes.
  readonly property bool active: cards.length > 0
  readonly property int sampleInterval: 2000
  readonly property int historyWindow: 60000
  readonly property bool detailed: cards.some(card => card.opened)
  readonly property bool revealed: detailed || cards.some(card => card.visible)
  readonly property string mode: detailed ? "details" : revealed ? "summary" : "hidden"
  property var metrics: ({})
  property var history: []
  property bool waiting: false
  property bool warmup: false
  signal command(string action)

  IpcHandler {
    target: "monitor"
    function toggle(): void { root.command("toggle"); }
    function close(): void { root.command("close"); }
  }

  function percent(value) {
    return value == null ? "—" : Math.round(value) + "%";
  }

  function sample() {
    if (!active || waiting || !helper.running) return;
    waiting = true;
    helper.write(mode + "\n");
  }

  function mergeDisplayFields(next) {
    const prev = root.metrics;
    if (!prev || next.total !== undefined) return next;
    const prevGpus = new Map((prev.gpus || []).map(g => [g.slot, g]));
    const gpus = (next.gpus || []).map(gpu => {
      const old = prevGpus.get(gpu.slot);
      if (!old || gpu.asleep) return gpu;
      const merged = Object.assign({}, gpu);
      for (const k of ["vram", "vramTotal", "gpuTemp", "gpuPower", "gpuMHz", "ramMin"]) {
        if (merged[k] === undefined && old[k] !== undefined) merged[k] = old[k];
      }
      return merged;
    });
    const merged = Object.assign({}, next, {gpus});
    for (const k of ["total", "used", "cpuTemp", "ssd", "ghz", "cpuPower", "perGpu"]) {
      if (merged[k] === undefined && prev[k] !== undefined) merged[k] = prev[k];
    }
    return merged;
  }

  onDetailedChanged: {
    if (detailed) {
      warmup = true;
      sample();
    } else if (metrics.rows) {
      metrics = Object.assign({}, metrics, {rows: []});
    }
  }

  onRevealedChanged: {
    if (revealed && !detailed) sample();
  }

  Timer {
    running: root.active
    interval: root.sampleInterval
    repeat: true
    onTriggered: root.sample()
  }
  Timer { id: retry; interval: 2000 }
  Timer { id: baseline; interval: 350; onTriggered: root.sample() }

  Process {
    id: helper
    command: ["python3", Quickshell.shellDir + "/monitor/sample.py"]
    stdinEnabled: true
    running: root.active && !retry.running
    onStarted: {
      root.warmup = true;
      root.sample();
    }
    onExited: {
      root.waiting = false;
      if (root.active) retry.restart();
    }
    stdout: SplitParser {
      onRead: line => {
        root.waiting = false;
        const next = JSON.parse(line);
        if (!root.active) return;
        const now = Date.now();
        const point = {time: now, cpu: next.cpu};
        for (const gpu of next.gpus) point[gpu.slot] = gpu.gpu;
        // Retain the segment crossing the left edge of the scrolling graph.
        const cutoff = now - root.historyWindow - root.sampleInterval;
        root.history = root.history.filter((p, i, points) =>
            p.time <= now && (points[i + 1]?.time ?? now) >= cutoff).concat([point]);
        // An in-flight hidden/summary sample still belongs in history when the panel opens.
        if (root.detailed && next.rows === undefined) {
          root.sample();
          return;
        }
        if (root.warmup) {
          root.warmup = false;
          baseline.restart();
        }
        if (!root.detailed) delete next.rows;
        root.metrics = root.mergeDisplayFields(next);
      }
    }
  }
}
