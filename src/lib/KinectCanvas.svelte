<script lang="ts">
  import { SKELETON_BONES, SKELETON_STATE, type KinectFrame, type User } from "./types";

  export type ViewMode = "rgb" | "depth" | "ir" | "off";

  let { frame, sensitivity, viewMode, jitterAmp, canvas = $bindable() }: {
    frame: KinectFrame | null;
    sensitivity: number;
    viewMode: ViewMode;
    jitterAmp: number; // 0..1 — amplifies natural NiTE noise on low-conf joints
    canvas?: HTMLCanvasElement;
  } = $props();

  let cachedRgb: HTMLImageElement | null = null;
  let cachedRgbSrc = "";
  let cachedDepth: HTMLImageElement | null = null;
  let cachedDepthSrc = "";
  let cachedIr: HTMLImageElement | null = null;
  let cachedIrSrc = "";

  const userFirstSeen = new Map<number, number>();

  $effect(() => {
    if (!frame || !canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    canvas.width = frame.width;
    canvas.height = frame.height;

    if (frame.rgb_jpeg_b64 && frame.rgb_jpeg_b64 !== cachedRgbSrc) {
      cachedRgbSrc = frame.rgb_jpeg_b64;
      const img = new Image();
      img.onload = () => { cachedRgb = img; redraw(ctx, frame!); };
      img.src = `data:image/jpeg;base64,${cachedRgbSrc}`;
    }
    if (frame.depth_jpeg_b64 && frame.depth_jpeg_b64 !== cachedDepthSrc) {
      cachedDepthSrc = frame.depth_jpeg_b64;
      const img = new Image();
      img.onload = () => { cachedDepth = img; redraw(ctx, frame!); };
      img.src = `data:image/jpeg;base64,${cachedDepthSrc}`;
    }
    if (frame.ir_jpeg_b64 && frame.ir_jpeg_b64 !== cachedIrSrc) {
      cachedIrSrc = frame.ir_jpeg_b64;
      const img = new Image();
      img.onload = () => { cachedIr = img; redraw(ctx, frame!); };
      img.src = `data:image/jpeg;base64,${cachedIrSrc}`;
    }

    redraw(ctx, frame);
  });

  function redraw(ctx: CanvasRenderingContext2D, f: KinectFrame) {
    const W = ctx.canvas.width, H = ctx.canvas.height;

    if (viewMode === "rgb" && cachedRgb) {
      ctx.drawImage(cachedRgb, 0, 0, W, H);
      ctx.fillStyle = "rgba(0, 20, 30, 0.2)";
      ctx.fillRect(0, 0, W, H);
    } else if (viewMode === "depth" && cachedDepth) {
      ctx.drawImage(cachedDepth, 0, 0, W, H);
    } else if (viewMode === "ir" && cachedIr) {
      ctx.drawImage(cachedIr, 0, 0, W, H);
    } else {
      const grad = ctx.createRadialGradient(W/2, H/2, 0, W/2, H/2, W*0.7);
      grad.addColorStop(0, "#0a141c");
      grad.addColorStop(1, "#000000");
      ctx.fillStyle = grad;
      ctx.fillRect(0, 0, W, H);
    }

    const activeIds = new Set(f.users.map(u => u.id));
    for (const id of [...userFirstSeen.keys()]) {
      if (!activeIds.has(id)) userFirstSeen.delete(id);
    }

    const now = performance.now();
    for (const user of f.users) {
      if (!userFirstSeen.has(user.id)) userFirstSeen.set(user.id, now);
      const age = now - userFirstSeen.get(user.id)!;
      if (user.state === SKELETON_STATE.TRACKED) {
        drawSkeleton(ctx, jitterUser(user, jitterAmp, now), sensitivity, age);
      } else {
        drawCalibratingMarker(ctx, user, age, now);
      }
    }

    drawVignette(ctx, W, H);
  }

  function drawCalibratingMarker(
    ctx: CanvasRenderingContext2D,
    user: User,
    ageMs: number,
    nowMs: number,
  ) {
    if (!user.com) return;
    const [cx, cy] = user.com;
    if (cx === 0 && cy === 0) return;
    const seconds = (ageMs / 1000).toFixed(1);
    const pulse = 0.5 + 0.5 * Math.sin(nowMs / 200);
    const r = 28 + pulse * 8;

    // Reticle ring
    ctx.strokeStyle = `rgba(255, 200, 80, ${0.4 + pulse * 0.4})`;
    ctx.lineWidth = 2;
    ctx.shadowBlur = 16;
    ctx.shadowColor = "#fa6";
    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, Math.PI * 2);
    ctx.stroke();

    // Tick marks at cardinal points
    ctx.lineWidth = 2.5;
    for (const a of [0, Math.PI/2, Math.PI, Math.PI*1.5]) {
      ctx.beginPath();
      ctx.moveTo(cx + Math.cos(a) * (r - 6), cy + Math.sin(a) * (r - 6));
      ctx.lineTo(cx + Math.cos(a) * (r + 6), cy + Math.sin(a) * (r + 6));
      ctx.stroke();
    }
    ctx.shadowBlur = 0;

    // Label
    ctx.fillStyle = "rgba(255, 200, 80, 0.95)";
    ctx.font = "bold 11px ui-monospace, Consolas, monospace";
    ctx.textAlign = "center";
    ctx.fillText(`CALIBRATING ${seconds}s`, cx, cy - r - 8);
    ctx.textAlign = "start";
  }

  // Map confidence (0..1) to a color: red -> amber -> green
  function confColor(c: number, alpha = 1): string {
    // Three-stop interpolation for smoother transition
    const stops = [
      { t: 0.0, r: 255, g: 30,  b: 30  }, // pure red
      { t: 0.5, r: 255, g: 200, b: 0   }, // pure yellow
      { t: 1.0, r: 30,  g: 255, b: 70  }, // pure green
    ];
    const cl = Math.max(0, Math.min(1, c));
    let a = stops[0], b = stops[1];
    if (cl >= 0.5) { a = stops[1]; b = stops[2]; }
    const k = (cl - a.t) / (b.t - a.t);
    const r = Math.round(a.r + (b.r - a.r) * k);
    const g = Math.round(a.g + (b.g - a.g) * k);
    const bl = Math.round(a.b + (b.b - a.b) * k);
    return `rgba(${r}, ${g}, ${bl}, ${alpha})`;
  }

  function userAvgConf(user: User, minConf: number): number {
    const vals: number[] = [];
    for (const j of Object.values(user.joints)) {
      if (j && j[3] >= minConf) vals.push(j[3]);
    }
    if (vals.length === 0) return 0;
    return vals.reduce((a, b) => a + b, 0) / vals.length;
  }

  function drawSkeleton(
    ctx: CanvasRenderingContext2D,
    user: User,
    minConf: number,
    ageMs: number,
  ) {
    const lockOn = Math.min(1, ageMs / 400);
    ctx.lineCap = "round";
    ctx.lineJoin = "round";

    // One color per skeleton based on user's averaged confidence.
    const avg = userAvgConf(user, minConf);
    const colCore  = confColor(avg, 1);
    const colMed   = confColor(avg, 0.55);
    const colAura  = confColor(avg, 0.20);
    const colHalo  = confColor(avg, 0.4);
    const glowCol  = confColor(avg, 0.9);

    // Three stroke passes — same color, different width/alpha for glow stack
    ctx.shadowColor = glowCol;

    ctx.strokeStyle = colAura;
    ctx.lineWidth = 14 * lockOn;
    ctx.shadowBlur = 28;
    drawBones(ctx, user, minConf);

    ctx.strokeStyle = colMed;
    ctx.lineWidth = 6 * lockOn;
    ctx.shadowBlur = 14;
    drawBones(ctx, user, minConf);

    ctx.strokeStyle = colCore;
    ctx.lineWidth = 2.5 * lockOn;
    ctx.shadowBlur = 6;
    drawBones(ctx, user, minConf);

    // Joint dots — same per-user color
    const pulse = ageMs < 400 ? (1 + Math.sin(ageMs / 40) * 0.4) : 1;
    for (const [name, j] of Object.entries(user.joints)) {
      if (!j || j[3] < minConf) continue;
      const isHead = name === "head";
      const isHand = name === "left_hand" || name === "right_hand";
      const r = (isHead ? 8 : isHand ? 5 : 4) * pulse;

      ctx.shadowBlur = 16;
      ctx.shadowColor = glowCol;
      ctx.fillStyle = colHalo;
      ctx.beginPath();
      ctx.arc(j[0], j[1], r * 1.8, 0, Math.PI * 2);
      ctx.fill();

      ctx.fillStyle = colCore;
      ctx.shadowBlur = 8;
      ctx.beginPath();
      ctx.arc(j[0], j[1], r, 0, Math.PI * 2);
      ctx.fill();
    }
    ctx.shadowBlur = 0;
  }

  // Apply per-joint jitter scaled by (1 - confidence). High-conf joints stay
  // put; low-conf "ghost" joints thrash — replicates real SLS dancing feel
  // by amplifying NiTE's own noise instead of fabricating new data.
  function jitterUser(user: User, amp: number, t: number): User {
    if (amp <= 0.001) return user;
    const out: User = { ...user, joints: {} };
    for (const [name, j] of Object.entries(user.joints)) {
      if (!j) continue;
      const inv = 1 - j[3]; // less confidence = more jitter
      const mag = amp * inv * 30; // up to 30px swing
      const seed = name.charCodeAt(0) + name.length * 7;
      const dx = (Math.sin(t / 60 + seed) + Math.sin(t / 27 + seed * 1.7)) * mag * 0.5;
      const dy = (Math.cos(t / 53 + seed * 0.9) + Math.sin(t / 33 + seed * 2.3)) * mag * 0.5;
      out.joints[name as keyof typeof user.joints] = [j[0] + dx, j[1] + dy, j[2], j[3]];
    }
    return out;
  }

  function drawBones(ctx: CanvasRenderingContext2D, user: User, minConf: number) {
    for (const [a, b] of SKELETON_BONES) {
      const ja = user.joints[a], jb = user.joints[b];
      if (!ja || !jb) continue;
      if (ja[3] < minConf || jb[3] < minConf) continue;
      ctx.beginPath();
      ctx.moveTo(ja[0], ja[1]);
      ctx.lineTo(jb[0], jb[1]);
      ctx.stroke();
    }
  }

  function drawVignette(ctx: CanvasRenderingContext2D, W: number, H: number) {
    const grad = ctx.createRadialGradient(W/2, H/2, W*0.4, W/2, H/2, W*0.78);
    grad.addColorStop(0, "rgba(0,0,0,0)");
    grad.addColorStop(1, "rgba(0,0,0,0.55)");
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, W, H);
  }
</script>

<canvas bind:this={canvas}></canvas>

<style>
  canvas { width: 100%; height: 100%; object-fit: contain; image-rendering: pixelated; }
</style>
