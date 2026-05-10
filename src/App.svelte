<script lang="ts">
  import { onMount, onDestroy } from "svelte";
  import { listen, type UnlistenFn } from "@tauri-apps/api/event";
  import { invoke } from "@tauri-apps/api/core";
  import KinectCanvas, { type ViewMode } from "./lib/KinectCanvas.svelte";
  import { startRecording, screenshotBlob, blobToBytes, type RecorderHandle } from "./lib/recorder";
  import type { KinectFrame } from "./lib/types";

  let frame = $state<KinectFrame | null>(null);
  let fps = $state(0);
  let status = $state("INIT");
  let sensitivity = $state(0.3);
  let jitterAmp = $state(0.5);
  let viewMode = $state<ViewMode>("rgb");
  let canvas: HTMLCanvasElement | undefined = $state();
  let panelOpen = $state(false);

  let recorder: RecorderHandle | null = $state(null);
  let recordSeconds = $state(0);
  let lastSavedPath = $state<string | null>(null);
  let toast = $state<string | null>(null);
  let now = $state(new Date());

  let initializing = $state(true);
  $effect(() => {
    initializing = true;
    frame = null;
    invoke('set_bridge_mode', { mode: viewMode === 'ir' ? 'ir' : 'skeleton' }).catch(console.error);
  });
  $effect(() => { if (frame) initializing = false; });

  let unlisten: UnlistenFn | null = null;
  let frameCount = 0;
  let fpsTimer: number, recTimer: number, clockTimer: number;

  onMount(async () => {
    unlisten = await listen<KinectFrame>("kinect-frame", (e) => {
      frame = e.payload;
      frameCount++;
    });
    fpsTimer = setInterval(() => { fps = frameCount; frameCount = 0; }, 1000);
    clockTimer = setInterval(() => { now = new Date(); }, 1000);
    status = "READY";
  });

  onDestroy(() => {
    unlisten?.();
    clearInterval(fpsTimer);
    clearInterval(recTimer);
    clearInterval(clockTimer);
  });

  async function toggleRecord() {
    if (!canvas) return;
    if (recorder?.isRecording()) {
      const blob = await recorder.stop();
      recorder = null;
      clearInterval(recTimer);
      recordSeconds = 0;
      const bytes = await blobToBytes(blob);
      lastSavedPath = await invoke<string>("save_capture", { ext: "webm", bytes: Array.from(bytes) });
      showToast("Video saved");
    } else {
      recorder = startRecording(canvas, 30);
      recordSeconds = 0;
      recTimer = setInterval(() => recordSeconds++, 1000);
    }
  }

  async function takeScreenshot() {
    if (!canvas) return;
    const blob = await screenshotBlob(canvas);
    const bytes = await blobToBytes(blob);
    lastSavedPath = await invoke<string>("save_capture", { ext: "png", bytes: Array.from(bytes) });
    showToast("Screenshot saved");
  }

  function showToast(msg: string) {
    toast = msg;
    setTimeout(() => { toast = null; }, 2000);
  }

  function fmt(s: number) {
    const m = Math.floor(s / 60), r = s % 60;
    return `${String(m).padStart(2, "0")}:${String(r).padStart(2, "0")}`;
  }

  function userDistance(idx: number): string {
    const torso = frame?.users[idx]?.joints.torso;
    if (!torso) return "—";
    return `${(torso[2] / 1000).toFixed(2)}`;
  }

  function avgConfidence(idx: number): number {
    const u = frame?.users[idx];
    if (!u) return 0;
    const vals = Object.values(u.joints).filter(j => j && j[3] > 0).map(j => j![3]);
    if (vals.length === 0) return 0;
    return vals.reduce((a, b) => a + b, 0) / vals.length;
  }

  function confLabel(c: number): string {
    if (c >= 0.85) return "HIGH";
    if (c >= 0.5)  return "MED";
    if (c >= 0.2)  return "LOW";
    return "GHOST";
  }

  function timestamp() {
    const pad = (n: number) => String(n).padStart(2, "0");
    return `${pad(now.getHours())}:${pad(now.getMinutes())}:${pad(now.getSeconds())}`;
  }
</script>

<main>
  <KinectCanvas {frame} {sensitivity} {viewMode} {jitterAmp} bind:canvas />

  <!-- Edge brackets — viewfinder feel -->
  <svg class="brackets" viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
    <path class="bk" d="M 1.5 6 L 1.5 1.5 L 6 1.5" />
    <path class="bk" d="M 94 1.5 L 98.5 1.5 L 98.5 6" />
    <path class="bk" d="M 98.5 94 L 98.5 98.5 L 94 98.5" />
    <path class="bk" d="M 6 98.5 L 1.5 98.5 L 1.5 94" />
  </svg>

  <!-- ============================ TOP BAR ============================ -->
  <header class="topbar">
    <div class="brand">
      <div class="logo">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <circle cx="12" cy="12" r="10" />
          <path d="M12 2 V 22 M2 12 H 22" />
          <circle cx="12" cy="12" r="3" fill="currentColor" />
        </svg>
      </div>
      <div class="brand-text">
        <div class="brand-name">SLS · K360</div>
        <div class="brand-sub">PARANORMAL SCANNER</div>
      </div>
    </div>

    <div class="status-cluster">
      <div class="stat">
        <div class="stat-label">STATUS</div>
        <div class="stat-val" class:ok={status === 'READY'}>
          <span class="dot" class:ok={status === 'READY'}></span>
          {status}
        </div>
      </div>
      <div class="divider"></div>
      <div class="stat">
        <div class="stat-label">FPS</div>
        <div class="stat-val mono">{String(fps).padStart(2, '0')}</div>
      </div>
      <div class="divider"></div>
      <div class="stat">
        <div class="stat-label">ENTITIES</div>
        <div class="stat-val mono" class:ok={frame && frame.users.length > 0}>
          {frame?.users.length ?? 0}
        </div>
      </div>
      <div class="divider"></div>
      <div class="stat">
        <div class="stat-label">TIME</div>
        <div class="stat-val mono">{timestamp()}</div>
      </div>
    </div>

    {#if recorder?.isRecording()}
      <div class="rec-pill">
        <span class="rec-dot"></span> REC {fmt(recordSeconds)}
      </div>
    {/if}
  </header>

  <!-- ============================ ENTITY CARDS (left side) ============================ -->
  {#if frame && frame.users.length > 0}
    <aside class="entity-stack">
      {#each frame.users.slice(0, 3) as user, i (user.id)}
        {@const c = avgConfidence(i)}
        <article class="entity-card" class:tracked={user.state === 2}>
          <div class="ent-head">
            <span class="ent-id">#{user.id}</span>
            {#if user.state === 2}
              <span class="ent-status ok">TRACKED</span>
            {:else}
              <span class="ent-status cal">CALIBRATING</span>
            {/if}
          </div>
          {#if user.state === 2}
            <div class="ent-row">
              <span class="ent-key">DIST</span>
              <span class="ent-val mono">{userDistance(i)}<span class="unit">m</span></span>
            </div>
            <div class="ent-row">
              <span class="ent-key">JOINTS</span>
              <span class="ent-val mono">{Object.values(user.joints).filter(j => j && j[3] >= sensitivity).length}<span class="unit">/15</span></span>
            </div>
            <div class="ent-row">
              <span class="ent-key">CONF</span>
              <span class="ent-val mono" class:cal={c < 0.5} class:err={c < 0.2}>
                {(c * 100).toFixed(0)}<span class="unit">%</span>
              </span>
            </div>
            <div class="conf-bar">
              <div class="conf-fill" class:cal={c < 0.5} class:err={c < 0.2} style="width: {c * 100}%"></div>
            </div>
            <div class="ent-tag" class:cal={c < 0.5} class:err={c < 0.2}>
              {confLabel(c)} CONFIDENCE
            </div>
          {/if}
        </article>
      {/each}
    </aside>
  {/if}

  <!-- ============================ BOTTOM CONTROL BAR ============================ -->
  <nav class="dock">
    <div class="dock-section view-modes" role="radiogroup" aria-label="View mode">
      {#snippet modeBtn(mode: ViewMode, label: string, iconPath: string)}
        <button
          class="mode-btn"
          class:active={viewMode === mode}
          onclick={() => viewMode = mode}
          aria-pressed={viewMode === mode}
        >
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
            {@html iconPath}
          </svg>
          <span>{label}</span>
        </button>
      {/snippet}

      {@render modeBtn("rgb", "RGB",
        '<rect x="3" y="5" width="18" height="14" rx="2"/><circle cx="12" cy="12" r="4"/><circle cx="12" cy="12" r="1.5" fill="currentColor"/>')}
      {@render modeBtn("depth", "DEPTH",
        '<path d="M3 12 H21"/><path d="M5 8 H19"/><path d="M7 16 H17"/><path d="M9 4 H15"/><path d="M9 20 H15"/>')}
      {@render modeBtn("ir", "IR",
        '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r="1.5" fill="currentColor"/><path d="M12 3 V 6"/><path d="M12 18 V 21"/><path d="M3 12 H 6"/><path d="M18 12 H 21"/>')}
      {@render modeBtn("off", "OFF",
        '<path d="M18.36 5.64 a 9 9 0 1 1 -12.72 0"/><line x1="12" y1="2" x2="12" y2="12"/>')}
    </div>

    <div class="dock-section primary">
      <button
        class="shutter"
        class:rec={recorder?.isRecording()}
        onclick={toggleRecord}
        aria-label="Record video"
      >
        <span class="shutter-ring"></span>
        <span class="shutter-core"></span>
        {#if recorder?.isRecording()}
          <span class="shutter-time">{fmt(recordSeconds)}</span>
        {/if}
      </button>
    </div>

    <div class="dock-section secondary">
      <button class="icon-btn" onclick={takeScreenshot} aria-label="Screenshot">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <path d="M23 19a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4l2-3h6l2 3h4a2 2 0 0 1 2 2z"/>
          <circle cx="12" cy="13" r="4"/>
        </svg>
        <span class="icon-label">SHOT</span>
      </button>
      <button class="icon-btn" class:active={panelOpen} onclick={() => panelOpen = !panelOpen} aria-label="Tune">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <line x1="4" y1="21" x2="4" y2="14"/><line x1="4" y1="10" x2="4" y2="3"/>
          <line x1="12" y1="21" x2="12" y2="12"/><line x1="12" y1="8" x2="12" y2="3"/>
          <line x1="20" y1="21" x2="20" y2="16"/><line x1="20" y1="12" x2="20" y2="3"/>
          <line x1="1" y1="14" x2="7" y2="14"/><line x1="9" y1="8" x2="15" y2="8"/><line x1="17" y1="16" x2="23" y2="16"/>
        </svg>
        <span class="icon-label">TUNE</span>
      </button>
    </div>
  </nav>

  <!-- ============================ TUNE PANEL (slide-up) ============================ -->
  {#if panelOpen}
    <section class="tune-panel" role="dialog" aria-label="Detection tuning">
      <header class="tune-head">
        <h2>DETECTION TUNING</h2>
        <button class="close-btn" onclick={() => panelOpen = false} aria-label="Close">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
            <line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/>
          </svg>
        </button>
      </header>
      <div class="tune-row">
        <div class="tune-label">
          <div class="tune-name">SENSITIVITY</div>
          <div class="tune-desc">Lower = include ghost candidates</div>
        </div>
        <input type="range" min="0" max="1" step="0.01" bind:value={sensitivity} />
        <div class="tune-val mono">{sensitivity.toFixed(2)}</div>
      </div>
      <div class="tune-row">
        <div class="tune-label">
          <div class="tune-name">JITTER AMP</div>
          <div class="tune-desc">Higher = ghost stick figures dance</div>
        </div>
        <input type="range" min="0" max="1" step="0.01" bind:value={jitterAmp} />
        <div class="tune-val mono">{jitterAmp.toFixed(2)}</div>
      </div>
    </section>
  {/if}

  <!-- ============================ INIT OVERLAY ============================ -->
  {#if initializing}
    <div class="init-overlay">
      <div class="init-card">
        <div class="init-spinner">
          <svg viewBox="0 0 50 50">
            <circle cx="25" cy="25" r="20" fill="none" stroke="rgba(103,232,249,0.15)" stroke-width="3"/>
            <circle cx="25" cy="25" r="20" fill="none" stroke="#67e8f9" stroke-width="3" stroke-linecap="round" stroke-dasharray="30 100"/>
          </svg>
        </div>
        <div class="init-title">CALIBRATING SENSOR</div>
        <div class="init-sub">
          {viewMode === 'ir'
            ? 'Engaging infrared array · Disabling skeletal tracker'
            : 'Acquiring depth stream · Initializing skeletal tracker'}
        </div>
      </div>
    </div>
  {/if}

  <!-- Toast -->
  {#if toast}
    <div class="toast">
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
        <polyline points="20 6 9 17 4 12"/>
      </svg>
      {toast}
    </div>
  {/if}
</main>

<style>
  :global(:root) {
    --bg: #02040a;
    --bg-card: rgba(7, 12, 24, 0.78);
    --bg-card-strong: rgba(2, 6, 18, 0.92);
    --border: rgba(103, 232, 249, 0.18);
    --border-strong: rgba(103, 232, 249, 0.5);
    --accent: #67e8f9;
    --accent-glow: rgba(103, 232, 249, 0.35);
    --ok: #34d399;
    --warn: #fbbf24;
    --err: #fb7185;
    --text: #e2e8f0;
    --text-dim: #94a3b8;
    --text-faint: #64748b;
  }
  :global(body) {
    margin: 0;
    background: var(--bg);
    color: var(--text);
    font-family: ui-monospace, "SF Mono", Consolas, monospace;
    -webkit-user-select: none; user-select: none;
    -webkit-touch-callout: none;
    -webkit-tap-highlight-color: transparent;
    overscroll-behavior: none;
    touch-action: manipulation;
  }
  main {
    position: relative; width: 100vw; height: 100vh;
    background: var(--bg); overflow: hidden;
  }

  /* === Edge brackets === */
  .brackets {
    position: absolute; inset: 0; width: 100%; height: 100%;
    pointer-events: none; z-index: 1;
  }
  .bk { fill: none; stroke: rgba(103, 232, 249, 0.45); stroke-width: 0.4; vector-effect: non-scaling-stroke; }

  /* === TOP BAR === */
  .topbar {
    position: absolute; top: 14px; left: 14px; right: 14px; z-index: 10;
    display: flex; align-items: center; gap: 16px;
    height: 56px;
    padding: 0 18px;
    background: var(--bg-card);
    border: 1px solid var(--border);
    border-radius: 10px;
    backdrop-filter: blur(12px);
    box-shadow: 0 4px 24px rgba(0, 0, 0, 0.5), inset 0 1px 0 rgba(255,255,255,0.04);
  }
  .brand { display: flex; align-items: center; gap: 12px; }
  .logo {
    width: 32px; height: 32px; color: var(--accent);
    filter: drop-shadow(0 0 8px var(--accent-glow));
  }
  .logo svg { width: 100%; height: 100%; }
  .brand-name {
    font-size: 14px; font-weight: 800; letter-spacing: 0.16em;
    color: var(--text);
  }
  .brand-sub {
    font-size: 9px; font-weight: 600; letter-spacing: 0.32em;
    color: var(--text-faint);
    margin-top: 1px;
  }

  .status-cluster {
    margin-left: auto;
    display: flex; align-items: center; gap: 16px;
  }
  .stat {
    display: flex; flex-direction: column; gap: 2px; min-width: 60px;
  }
  .stat-label {
    font-size: 9px; font-weight: 600; letter-spacing: 0.18em;
    color: var(--text-faint);
  }
  .stat-val {
    font-size: 14px; font-weight: 700; letter-spacing: 0.06em;
    color: var(--text);
    display: flex; align-items: center; gap: 6px;
  }
  .stat-val.ok { color: var(--ok); }
  .stat-val.mono { font-variant-numeric: tabular-nums; }
  .dot {
    width: 7px; height: 7px; border-radius: 50%; background: var(--text-faint);
  }
  .dot.ok {
    background: var(--ok);
    box-shadow: 0 0 10px var(--ok);
    animation: pulse-ok 2s ease-in-out infinite;
  }
  @keyframes pulse-ok { 50% { opacity: 0.55; } }
  .divider {
    width: 1px; height: 28px; background: var(--border);
  }

  .rec-pill {
    display: flex; align-items: center; gap: 8px;
    padding: 8px 14px;
    background: rgba(251, 113, 133, 0.15);
    border: 1px solid rgba(251, 113, 133, 0.6);
    border-radius: 999px;
    font-size: 12px; font-weight: 800; letter-spacing: 0.16em;
    color: #fecdd3;
    box-shadow: 0 0 16px rgba(251, 113, 133, 0.35);
  }
  .rec-dot {
    width: 10px; height: 10px; border-radius: 50%; background: var(--err);
    box-shadow: 0 0 10px var(--err);
    animation: rec-pulse 1s ease-in-out infinite;
  }
  @keyframes rec-pulse { 50% { opacity: 0.25; } }

  /* === ENTITY CARDS === */
  .entity-stack {
    position: absolute; left: 14px; top: 88px; z-index: 8;
    display: flex; flex-direction: column; gap: 10px;
    width: 240px;
  }
  .entity-card {
    background: var(--bg-card);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 12px 14px;
    backdrop-filter: blur(12px);
    box-shadow: 0 4px 16px rgba(0,0,0,0.4);
    animation: card-in 250ms ease-out;
  }
  @keyframes card-in {
    from { opacity: 0; transform: translateX(-8px); }
    to { opacity: 1; transform: translateX(0); }
  }
  .entity-card.tracked {
    border-color: rgba(52, 211, 153, 0.4);
    box-shadow: 0 0 16px rgba(52, 211, 153, 0.15), 0 4px 16px rgba(0,0,0,0.4);
  }
  .ent-head {
    display: flex; justify-content: space-between; align-items: center;
    margin-bottom: 8px;
  }
  .ent-id {
    font-size: 11px; font-weight: 700; letter-spacing: 0.14em;
    color: var(--text-dim);
  }
  .ent-status {
    font-size: 10px; font-weight: 800; letter-spacing: 0.2em;
    padding: 3px 8px; border-radius: 4px;
  }
  .ent-status.ok {
    background: rgba(52, 211, 153, 0.15); color: var(--ok);
    border: 1px solid rgba(52, 211, 153, 0.4);
  }
  .ent-status.cal {
    background: rgba(251, 191, 36, 0.15); color: var(--warn);
    border: 1px solid rgba(251, 191, 36, 0.4);
  }
  .ent-row {
    display: flex; justify-content: space-between; align-items: baseline;
    padding: 4px 0;
    font-size: 12px;
  }
  .ent-key {
    color: var(--text-faint); font-weight: 600; letter-spacing: 0.12em;
  }
  .ent-val {
    color: var(--text); font-weight: 700;
    font-variant-numeric: tabular-nums;
  }
  .ent-val.cal { color: var(--warn); }
  .ent-val.err { color: var(--err); }
  .unit { color: var(--text-faint); font-weight: 500; margin-left: 2px; font-size: 10px; }

  .conf-bar {
    margin-top: 10px;
    height: 4px; background: rgba(255,255,255,0.06);
    border-radius: 2px; overflow: hidden;
  }
  .conf-fill {
    height: 100%; background: var(--ok);
    border-radius: 2px;
    transition: width 200ms ease;
    box-shadow: 0 0 8px currentColor;
    color: var(--ok);
  }
  .conf-fill.cal { background: var(--warn); color: var(--warn); }
  .conf-fill.err { background: var(--err); color: var(--err); }
  .ent-tag {
    margin-top: 8px;
    font-size: 10px; font-weight: 800; letter-spacing: 0.22em;
    color: var(--ok);
    text-align: center;
  }
  .ent-tag.cal { color: var(--warn); }
  .ent-tag.err { color: var(--err); }

  /* === BOTTOM DOCK === */
  .dock {
    position: absolute; bottom: 14px; left: 50%; transform: translateX(-50%); z-index: 10;
    display: flex; align-items: center; gap: 14px;
    padding: 12px 16px;
    background: var(--bg-card);
    border: 1px solid var(--border);
    border-radius: 18px;
    backdrop-filter: blur(14px);
    box-shadow: 0 8px 32px rgba(0,0,0,0.6), inset 0 1px 0 rgba(255,255,255,0.04);
  }
  .dock-section { display: flex; align-items: center; gap: 6px; }

  /* View modes */
  .view-modes { gap: 4px; padding: 4px; background: rgba(255,255,255,0.03); border-radius: 12px; }
  .mode-btn {
    display: flex; flex-direction: column; align-items: center; gap: 3px;
    min-width: 64px; min-height: 56px;
    padding: 8px 10px;
    background: transparent;
    border: 1px solid transparent;
    border-radius: 9px;
    color: var(--text-dim);
    font-family: inherit; font-size: 10px; font-weight: 800;
    letter-spacing: 0.16em;
    cursor: pointer;
    transition: background 150ms, color 150ms, border-color 150ms, transform 100ms;
  }
  .mode-btn svg { width: 22px; height: 22px; }
  .mode-btn:active { transform: scale(0.94); }
  .mode-btn.active {
    background: rgba(103, 232, 249, 0.12);
    color: var(--accent);
    border-color: rgba(103, 232, 249, 0.45);
    box-shadow: 0 0 12px rgba(103,232,249,0.2);
  }

  /* Shutter (record) button */
  .primary { padding: 0 8px; }
  .shutter {
    position: relative;
    width: 64px; height: 64px;
    background: transparent;
    border: 0;
    cursor: pointer;
    padding: 0;
    transition: transform 100ms;
  }
  .shutter:active { transform: scale(0.92); }
  .shutter-ring {
    position: absolute; inset: 0;
    border-radius: 50%;
    border: 3px solid #fff;
    box-shadow: 0 0 16px rgba(255,255,255,0.25);
  }
  .shutter-core {
    position: absolute; inset: 6px;
    border-radius: 50%;
    background: var(--err);
    box-shadow: 0 0 14px rgba(251,113,133,0.6), inset 0 0 8px rgba(0,0,0,0.3);
    transition: border-radius 200ms, inset 200ms;
  }
  .shutter.rec .shutter-core {
    border-radius: 8px;
    inset: 18px;
    animation: rec-pulse-core 1.4s ease-in-out infinite;
  }
  @keyframes rec-pulse-core {
    50% { box-shadow: 0 0 24px rgba(251,113,133,1); }
  }
  .shutter-time {
    position: absolute; top: 100%; left: 50%; transform: translateX(-50%);
    margin-top: 4px;
    font-size: 10px; font-weight: 800; letter-spacing: 0.12em;
    color: var(--err);
    white-space: nowrap;
    font-variant-numeric: tabular-nums;
  }

  /* Icon buttons (right) */
  .icon-btn {
    display: flex; flex-direction: column; align-items: center; gap: 3px;
    min-width: 56px; min-height: 56px;
    padding: 8px 6px;
    background: transparent;
    border: 1px solid transparent;
    border-radius: 9px;
    color: var(--text-dim);
    font-family: inherit; font-size: 9px; font-weight: 800;
    letter-spacing: 0.18em;
    cursor: pointer;
    transition: background 150ms, color 150ms, transform 100ms;
  }
  .icon-btn svg { width: 22px; height: 22px; }
  .icon-btn:active { transform: scale(0.94); background: rgba(255,255,255,0.05); }
  .icon-btn.active { color: var(--accent); background: rgba(103,232,249,0.1); border-color: rgba(103,232,249,0.3); }

  /* === TUNE PANEL === */
  .tune-panel {
    position: absolute;
    bottom: 100px; left: 50%; transform: translateX(-50%);
    width: min(560px, calc(100vw - 28px));
    z-index: 11;
    background: var(--bg-card-strong);
    border: 1px solid var(--border-strong);
    border-radius: 14px;
    padding: 18px 22px 22px;
    backdrop-filter: blur(20px);
    box-shadow: 0 20px 60px rgba(0,0,0,0.7), 0 0 24px rgba(103,232,249,0.15);
    animation: panel-up 220ms cubic-bezier(0.32, 0.72, 0.24, 1);
  }
  @keyframes panel-up {
    from { opacity: 0; transform: translateX(-50%) translateY(16px); }
    to { opacity: 1; transform: translateX(-50%) translateY(0); }
  }
  .tune-head {
    display: flex; justify-content: space-between; align-items: center;
    margin-bottom: 16px;
    padding-bottom: 12px;
    border-bottom: 1px solid var(--border);
  }
  .tune-head h2 {
    margin: 0; font-size: 12px; font-weight: 800; letter-spacing: 0.22em;
    color: var(--accent);
  }
  .close-btn {
    width: 32px; height: 32px;
    background: transparent; border: 1px solid var(--border);
    border-radius: 8px; color: var(--text-dim);
    cursor: pointer;
    display: flex; align-items: center; justify-content: center;
  }
  .close-btn:active { background: rgba(255,255,255,0.05); }
  .close-btn svg { width: 16px; height: 16px; }
  .tune-row {
    display: grid; grid-template-columns: 200px 1fr 64px;
    align-items: center; gap: 16px;
    padding: 10px 0;
  }
  .tune-name {
    font-size: 12px; font-weight: 800; letter-spacing: 0.16em;
    color: var(--text);
  }
  .tune-desc {
    font-size: 10px; font-weight: 500; color: var(--text-faint);
    margin-top: 3px; letter-spacing: 0.05em; text-transform: none;
  }
  .tune-val {
    font-size: 16px; font-weight: 800; color: var(--accent);
    text-align: right;
    font-variant-numeric: tabular-nums;
  }

  /* Range styling */
  input[type="range"] {
    -webkit-appearance: none; appearance: none;
    background: transparent; width: 100%;
    height: 36px;
    cursor: pointer;
  }
  input[type="range"]::-webkit-slider-runnable-track {
    height: 6px; border-radius: 3px;
    background: linear-gradient(to right, var(--accent) 0%, var(--accent) var(--p, 0%), rgba(255,255,255,0.08) var(--p, 0%), rgba(255,255,255,0.08) 100%);
    background: rgba(255,255,255,0.08);
  }
  input[type="range"]::-webkit-slider-thumb {
    -webkit-appearance: none; appearance: none;
    width: 22px; height: 22px;
    border-radius: 50%;
    background: var(--accent);
    border: 3px solid #fff;
    margin-top: -8px; cursor: pointer;
    box-shadow: 0 0 12px var(--accent-glow), 0 2px 6px rgba(0,0,0,0.5);
    transition: transform 100ms;
  }
  input[type="range"]:active::-webkit-slider-thumb { transform: scale(1.2); }
  input[type="range"]::-moz-range-track {
    height: 6px; border-radius: 3px; background: rgba(255,255,255,0.08);
  }
  input[type="range"]::-moz-range-thumb {
    width: 22px; height: 22px; border-radius: 50%;
    background: var(--accent); border: 3px solid #fff;
    box-shadow: 0 0 12px var(--accent-glow);
  }

  /* === INIT OVERLAY === */
  .init-overlay {
    position: absolute; inset: 0; z-index: 100;
    display: flex; align-items: center; justify-content: center;
    background: radial-gradient(ellipse at center, rgba(2,6,18,0.85), rgba(0,0,0,0.97));
    backdrop-filter: blur(4px);
  }
  .init-card {
    text-align: center;
    padding: 32px 56px;
    background: var(--bg-card-strong);
    border: 1px solid var(--border-strong);
    border-radius: 16px;
    box-shadow: 0 20px 60px rgba(0,0,0,0.8), 0 0 40px rgba(103,232,249,0.2);
  }
  .init-spinner {
    width: 56px; height: 56px; margin: 0 auto 18px;
    animation: spin 1.2s linear infinite;
  }
  @keyframes spin { to { transform: rotate(360deg); } }
  .init-title {
    font-size: 14px; font-weight: 800; letter-spacing: 0.24em;
    color: var(--accent);
  }
  .init-sub {
    margin-top: 10px;
    font-size: 11px; font-weight: 500;
    color: var(--text-dim);
    letter-spacing: 0.05em;
    text-transform: none;
    max-width: 320px; line-height: 1.6;
  }

  /* === Toast === */
  .toast {
    position: absolute;
    top: 92px; left: 50%; transform: translateX(-50%);
    z-index: 50;
    display: flex; align-items: center; gap: 10px;
    padding: 12px 18px;
    background: var(--bg-card-strong);
    border: 1px solid var(--ok);
    border-radius: 10px;
    color: var(--ok);
    font-size: 12px; font-weight: 700; letter-spacing: 0.12em;
    box-shadow: 0 8px 24px rgba(0,0,0,0.6), 0 0 18px rgba(52,211,153,0.3);
    animation: toast-in 200ms ease-out;
  }
  .toast svg { width: 18px; height: 18px; }
  @keyframes toast-in {
    from { opacity: 0; transform: translate(-50%, -8px); }
    to { opacity: 1; transform: translate(-50%, 0); }
  }

  /* === Responsive: Pi 7" 800x480 / 1024x600 === */
  @media (max-width: 1024px) {
    .topbar { height: 52px; padding: 0 14px; gap: 12px; }
    .brand-text { display: none; }
    .status-cluster { gap: 12px; }
    .stat { min-width: 50px; }
    .stat-val { font-size: 13px; }
    .entity-stack { width: 200px; top: 78px; }
  }
  @media (max-width: 820px) {
    .topbar { height: 48px; padding: 0 12px; }
    .stat { min-width: 44px; }
    .stat-label { font-size: 8px; }
    .stat-val { font-size: 12px; }
    .divider { height: 22px; }
    .entity-stack { width: 180px; top: 70px; }
    .dock { padding: 10px 12px; gap: 10px; }
    .mode-btn { min-width: 54px; min-height: 50px; padding: 6px 8px; font-size: 9px; }
    .mode-btn svg { width: 18px; height: 18px; }
    .shutter { width: 56px; height: 56px; }
    .icon-btn { min-width: 48px; min-height: 50px; }
    .tune-row { grid-template-columns: 140px 1fr 50px; gap: 12px; }
  }
</style>
