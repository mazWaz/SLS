// kinect-bridge: Kinect v1 + OpenNI2 + NiTE2 -> JSON frames on stdout
//
// Output (one JSON object per line):
//   {"t":<ms>,"width":W,"height":H,
//    "users":[{"id":N,"joints":{"head":[x,y,z,conf],...}}],
//    "rgb_jpeg_b64":"..."}
//
// Build: see CMakeLists.txt. Requires OpenNI2 + NiTE2 redist.

#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <OpenNI.h>
#include <NiTE.h>

#include <atomic>
#include <chrono>
#include <thread>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>
#include <csignal>

#ifdef _WIN32
#include <windows.h>
#include <direct.h>
#endif
#include <algorithm>

#include "jpeg_encoder.hpp"

// chdir to the directory containing this executable so OpenNI/NiTE find
// their relative `OpenNI2/` and `NiTE2/` data folders regardless of how
// the process was spawned (e.g. from Tauri with a different cwd).
static void chdir_to_exe_dir() {
#ifdef _WIN32
  wchar_t path[MAX_PATH];
  DWORD n = GetModuleFileNameW(NULL, path, MAX_PATH);
  if (n == 0 || n == MAX_PATH) return;
  for (DWORD i = n; i > 0; --i) {
    if (path[i - 1] == L'\\' || path[i - 1] == L'/') {
      path[i - 1] = L'\0';
      break;
    }
  }
  _wchdir(path);
#endif
}

using namespace std;

static atomic<bool> g_running{true};
static void on_sigint(int) { g_running = false; }

static int64_t now_ms() {
  using namespace chrono;
  return duration_cast<milliseconds>(
    steady_clock::now().time_since_epoch()).count();
}

// NiTE joint enum -> JSON key
static const char* joint_name(nite::JointType t) {
  switch (t) {
    case nite::JOINT_HEAD:           return "head";
    case nite::JOINT_NECK:           return "neck";
    case nite::JOINT_LEFT_SHOULDER:  return "left_shoulder";
    case nite::JOINT_RIGHT_SHOULDER: return "right_shoulder";
    case nite::JOINT_LEFT_ELBOW:     return "left_elbow";
    case nite::JOINT_RIGHT_ELBOW:    return "right_elbow";
    case nite::JOINT_LEFT_HAND:      return "left_hand";
    case nite::JOINT_RIGHT_HAND:     return "right_hand";
    case nite::JOINT_TORSO:          return "torso";
    case nite::JOINT_LEFT_HIP:       return "left_hip";
    case nite::JOINT_RIGHT_HIP:      return "right_hip";
    case nite::JOINT_LEFT_KNEE:      return "left_knee";
    case nite::JOINT_RIGHT_KNEE:     return "right_knee";
    case nite::JOINT_LEFT_FOOT:      return "left_foot";
    case nite::JOINT_RIGHT_FOOT:     return "right_foot";
    default: return nullptr;
  }
}

int main(int argc, char** argv) {
  signal(SIGINT, on_sigint);
  signal(SIGTERM, on_sigint);
  // Self-locate: chdir to the directory of this executable. Required for
  // OpenNI's relative driver loading (Drivers/) and NiTE's relative data
  // path (NiTE2/). Tauri's current_dir setting only sets initial cwd; some
  // OpenNI internals re-resolve paths from process exe location.
  chdir_to_exe_dir();

  // Background thread: shut down cleanly when stdin closes (parent killed).
  // Lets us call OpenNI::shutdown() so the Kinect device releases promptly.
  std::thread stdin_watcher([]() {
    char c;
    while (g_running && fread(&c, 1, 1, stdin) == 1) {
      // Optional: handle command bytes here in future
    }
    g_running = false;
  });
  stdin_watcher.detach();

  // Mode: "skeleton" (depth + RGB + NiTE tracking, default) or
  //       "ir" (RGB + IR only, no tracking — Kinect v1 can't do IR + depth)
  bool ir_mode = false;
  for (int i = 1; i < argc; ++i) {
    if (std::string(argv[i]) == "--mode=ir") ir_mode = true;
  }
  fprintf(stderr, "mode: %s\n", ir_mode ? "ir" : "skeleton");

  // --- OpenNI init ----------------------------------------------------------
  if (openni::OpenNI::initialize() != openni::STATUS_OK) {
    fprintf(stderr, "OpenNI init failed: %s\n",
            openni::OpenNI::getExtendedError());
    return 1;
  }

  openni::Device device;
  if (device.open(openni::ANY_DEVICE) != openni::STATUS_OK) {
    fprintf(stderr, "Device open failed: %s\n",
            openni::OpenNI::getExtendedError());
    return 2;
  }

  // Color cannot coexist with IR on Kinect v1 (driver crashes), so we
  // only start color when NOT in IR mode.
  openni::VideoStream color;
  bool has_color = false;
  if (!ir_mode && color.create(device, openni::SENSOR_COLOR) == openni::STATUS_OK) {
    if (color.start() == openni::STATUS_OK) has_color = true;
  }

  // IR stream — only enabled in ir_mode (cannot coexist with depth on v1)
  openni::VideoStream ir;
  bool has_ir = false;
  if (ir_mode && ir.create(device, openni::SENSOR_IR) == openni::STATUS_OK) {
    // List supported IR video modes and pick the first GRAY16 one.
    const auto& sensorInfo = ir.getSensorInfo();
    const auto& modes = sensorInfo.getSupportedVideoModes();
    fprintf(stderr, "IR supported modes:\n");
    int picked = -1;
    for (int i = 0; i < modes.getSize(); ++i) {
      const auto& m = modes[i];
      fprintf(stderr, "  [%d] %dx%d @ %dfps fmt=%d\n", i,
              m.getResolutionX(), m.getResolutionY(),
              m.getFps(), (int)m.getPixelFormat());
      if (picked < 0 && m.getPixelFormat() == openni::PIXEL_FORMAT_GRAY16) {
        picked = i;
      }
    }
    if (picked >= 0) {
      ir.setVideoMode(modes[picked]);
    }
    ir.setMirroringEnabled(false);
    if (ir.start() == openni::STATUS_OK) {
      has_ir = true;
      fprintf(stderr, "ir stream started %dx%d\n",
              ir.getVideoMode().getResolutionX(),
              ir.getVideoMode().getResolutionY());
    } else {
      fprintf(stderr, "ir start failed: %s\n",
              openni::OpenNI::getExtendedError());
    }
  }

  // --- NiTE init (skeleton mode only) ---------------------------------------
  nite::UserTracker user_tracker;
  if (!ir_mode) {
    if (nite::NiTE::initialize() != nite::STATUS_OK) {
      fprintf(stderr, "NiTE init failed\n");
      return 3;
    }
    if (user_tracker.create(&device) != nite::STATUS_OK) {
      fprintf(stderr, "UserTracker create failed\n");
      return 4;
    }
    // Zero smoothing = instant joint updates, no temporal averaging.
    user_tracker.setSkeletonSmoothingFactor(0.0f);
  }

  fprintf(stderr, "kinect-bridge ready\n");

  // --- Main loop ------------------------------------------------------------
  JpegEncoder jpeg(35);  // low quality = much faster encode, frees CPU for NiTE
  vector<unsigned char> jpeg_buf;
  string out;
  out.reserve(64 * 1024);

  while (g_running) {
    int W = 640, H = 480;
    nite::UserTrackerFrameRef frame;
    openni::VideoFrameRef cached_ir;  // read once per loop in IR mode

    if (!ir_mode) {
      if (user_tracker.readFrame(&frame) != nite::STATUS_OK) continue;
      W = frame.getDepthFrame().getWidth();
      H = frame.getDepthFrame().getHeight();
    } else {
      if (!has_ir || ir.readFrame(&cached_ir) != openni::STATUS_OK || !cached_ir.isValid()) {
        std::this_thread::sleep_for(std::chrono::milliseconds(33));
        continue;
      }
      W = cached_ir.getWidth();
      H = cached_ir.getHeight();
    }

    out.clear();
    out += "{\"t\":";
    out += to_string(now_ms());
    out += ",\"width\":" + to_string(W);
    out += ",\"height\":" + to_string(H);
    out += ",\"users\":[";

    bool first_user = true;
    if (!ir_mode) {
    const nite::Array<nite::UserData>& users = frame.getUsers();
    for (int i = 0; i < users.getSize(); ++i) {
      const nite::UserData& u = users[i];
      // Start skeleton tracking once when user candidate first appears.
      // Calling this every frame resets internal state and prevents lock.
      if (u.isNew()) {
        user_tracker.startSkeletonTracking(u.getId());
      }
      const auto& sk = u.getSkeleton();
      auto state = sk.getState();
      if (state == nite::SKELETON_NONE) continue;

      // Build joints — keep low-confidence joints as long as they have a
      // valid position (these are the classic SLS "ghost" detections).
      std::string joints_json;
      joints_json.reserve(512);
      bool first_j = true;
      bool any_valid = false;
      auto safe = [](float v) { return std::isfinite(v) ? v : 0.0f; };
      for (int t = 0; t <= nite::JOINT_RIGHT_FOOT; ++t) {
        const auto jt = static_cast<nite::JointType>(t);
        const char* name = joint_name(jt);
        if (!name) continue;
        const auto j = sk.getJoint(jt);
        float wx = j.getPosition().x,
              wy = j.getPosition().y,
              wz = j.getPosition().z;
        float px = 0, py = 0;
        user_tracker.convertJointCoordinatesToDepth(wx, wy, wz, &px, &py);
        float conf = safe(j.getPositionConfidence());
        px = safe(px); py = safe(py); wz = safe(wz);
        // Skip only joints that are PURE garbage: pos NaN (sanitized to 0)
        // AND no confidence. Low-conf joints with valid position stay.
        bool pos_garbage = (px == 0.0f && py == 0.0f);
        if (pos_garbage && conf <= 0.0f) continue;
        any_valid = true;
        // Bump zero-confidence joints to 0.01 so they show up at SENS=0
        // but get filtered immediately as SENS rises above 0.
        if (conf <= 0.0f) conf = 0.01f;
        if (!first_j) joints_json += ",";
        first_j = false;
        char buf[128];
        snprintf(buf, sizeof(buf),
                 "\"%s\":[%.1f,%.1f,%.1f,%.3f]",
                 name, px, py, wz, conf);
        joints_json += buf;
      }
      if (!any_valid) continue;

      if (!first_user) out += ",";
      first_user = false;
      // Center of mass — useful for placing a "CALIBRATING" indicator
      // before the skeleton has locked on.
      auto com = u.getCenterOfMass();
      float cmx = 0, cmy = 0;
      user_tracker.convertJointCoordinatesToDepth(
        safe(com.x), safe(com.y), safe(com.z), &cmx, &cmy);
      cmx = safe(cmx); cmy = safe(cmy);

      out += "{\"id\":" + to_string(u.getId());
      out += ",\"state\":" + to_string((int)state);
      char combuf[64];
      snprintf(combuf, sizeof(combuf), ",\"com\":[%.1f,%.1f,%.1f]",
               cmx, cmy, safe(com.z));
      out += combuf;
      out += ",\"joints\":{" + joints_json + "}}";
    }
    } // !ir_mode
    out += "]";

    // RGB / depth / IR rotate across consecutive frames so each stdout
    // line stays small enough for reliable parsing (~40-50KB per JPEG).
    static int frame_n = 0;
    int parity = frame_n++ % 3;

    if (has_color && parity == 0) {
      openni::VideoFrameRef cf;
      if (color.readFrame(&cf) == openni::STATUS_OK && cf.isValid()) {
        jpeg_buf.clear();
        if (jpeg.encode_rgb888(
              static_cast<const uint8_t*>(cf.getData()),
              cf.getWidth(), cf.getHeight(), jpeg_buf)) {
          out += ",\"rgb_jpeg_b64\":\"";
          jpeg.base64_append(jpeg_buf, out);
          out += "\"";
        }
      }
    }

    // IR jpeg — encode the frame we already read above (no double-read).
    // In IR mode we emit IR every frame for max smoothness.
    if (ir_mode && cached_ir.isValid()) {
      const uint16_t* p = static_cast<const uint16_t*>(cached_ir.getData());
      int iW = cached_ir.getWidth(), iH = cached_ir.getHeight();
      static std::vector<uint8_t> ir_rgb;
      ir_rgb.resize(iW * iH * 3);
      uint16_t maxv = 1;
      for (int i = 0; i < std::min(iW*iH, 1024); ++i) if (p[i] > maxv) maxv = p[i];
      if (maxv < 256) maxv = 256;
      for (int i = 0; i < iW * iH; ++i) {
        uint8_t v = (uint8_t)std::min(255, (int)((uint32_t)p[i] * 255 / maxv));
        ir_rgb[i*3+0] = (uint8_t)(v * 0.6f);
        ir_rgb[i*3+1] = v;
        ir_rgb[i*3+2] = (uint8_t)(v * 0.6f);
      }
      jpeg_buf.clear();
      if (jpeg.encode_rgb888(ir_rgb.data(), iW, iH, jpeg_buf)) {
        out += ",\"ir_jpeg_b64\":\"";
        jpeg.base64_append(jpeg_buf, out);
        out += "\"";
      }
    }

    // Depth jpeg (only in skeleton mode)
    static std::vector<uint8_t> depth_rgb;
    if (!ir_mode && frame.getDepthFrame().isValid() && parity == 1) {
    const auto& depthFrame = frame.getDepthFrame();
      const uint16_t* d = static_cast<const uint16_t*>(depthFrame.getData());
      int dW = depthFrame.getWidth();
      int dH = depthFrame.getHeight();
      depth_rgb.resize(dW * dH * 3);
      // Spooky "depth scanner" palette: pure black for unknown / very far,
      // cold cyan-white for close objects, with posterized bands every
      // ~250mm so surfaces show topographic contour lines (eerie scanner
      // look used in forensic / paranormal aesthetics).
      const float dmin = 500.0f, dmax = 4000.0f;
      for (int i = 0; i < dW * dH; ++i) {
        uint16_t mm = d[i];
        uint8_t r = 0, g = 0, b = 0;
        if (mm > 0) {
          float t = (float(mm) - dmin) / (dmax - dmin);
          if (t < 0) t = 0; else if (t > 1) t = 1;
          // Closer = brighter, farther = darker
          float bright = 1.0f - t;
          // Posterize into 8 bands for the scanner-banding effect
          bright = std::floor(bright * 8.0f) / 8.0f;
          // Cold cyan-white tint
          uint8_t v = (uint8_t)(bright * 255.0f);
          r = (uint8_t)(v * 0.78f);
          g = (uint8_t)(v * 0.92f);
          b = v;
          // Black contour line at every band edge (gives the topographic feel)
          float frac = (float(mm) - dmin) / (dmax - dmin) * 8.0f;
          frac = frac - std::floor(frac);
          if (frac < 0.06f) {
            r = (uint8_t)(r * 0.3f);
            g = (uint8_t)(g * 0.3f);
            b = (uint8_t)(b * 0.3f);
          }
        }
        depth_rgb[i*3+0] = r;
        depth_rgb[i*3+1] = g;
        depth_rgb[i*3+2] = b;
      }
      jpeg_buf.clear();
      if (jpeg.encode_rgb888(depth_rgb.data(), dW, dH, jpeg_buf)) {
        out += ",\"depth_jpeg_b64\":\"";
        jpeg.base64_append(jpeg_buf, out);
        out += "\"";
      }
    }

    out += "}\n";
    fwrite(out.data(), 1, out.size(), stdout);
    fflush(stdout);
  }

  if (!ir_mode) nite::NiTE::shutdown();
  openni::OpenNI::shutdown();
  return 0;
}
