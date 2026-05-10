// Canvas recorder + screenshot helpers.
// Uses MediaRecorder API on a Canvas.captureStream() — works in Tauri's webview
// (Edge WebView2 on Windows, WebKitGTK on Linux/Pi).

export interface RecorderHandle {
  stop: () => Promise<Blob>;
  isRecording: () => boolean;
}

export function startRecording(
  canvas: HTMLCanvasElement,
  fps = 30,
): RecorderHandle {
  const stream = canvas.captureStream(fps);

  // Pick the first supported codec. WebM/VP9 is widely supported; WebKitGTK
  // may need VP8 fallback.
  const candidates = [
    "video/webm;codecs=vp9",
    "video/webm;codecs=vp8",
    "video/webm",
    "video/mp4",
  ];
  const mimeType = candidates.find((m) => MediaRecorder.isTypeSupported(m));
  if (!mimeType) throw new Error("No supported MediaRecorder mime type");

  const chunks: Blob[] = [];
  const rec = new MediaRecorder(stream, { mimeType, videoBitsPerSecond: 4_000_000 });
  rec.ondataavailable = (e) => { if (e.data.size > 0) chunks.push(e.data); };
  rec.start(1000);

  let recording = true;
  return {
    isRecording: () => recording,
    stop: () =>
      new Promise<Blob>((resolve) => {
        rec.onstop = () => {
          recording = false;
          resolve(new Blob(chunks, { type: mimeType }));
        };
        rec.stop();
        for (const t of stream.getTracks()) t.stop();
      }),
  };
}

export function screenshotBlob(canvas: HTMLCanvasElement): Promise<Blob> {
  return new Promise((resolve, reject) => {
    canvas.toBlob(
      (b) => (b ? resolve(b) : reject(new Error("toBlob failed"))),
      "image/png",
    );
  });
}

export async function blobToBytes(b: Blob): Promise<Uint8Array> {
  return new Uint8Array(await b.arrayBuffer());
}
