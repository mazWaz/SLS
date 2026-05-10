// Minimal JPEG encoder wrapper. Uses libjpeg-turbo if available, else stb_image_write.
// For max FPS on Pi, install libjpeg-turbo (hardware-accelerated on ARM).
//
// This stub uses stb_image_write fallback; replace with turbojpeg when ready.

#define STB_IMAGE_WRITE_IMPLEMENTATION
#define STBIW_ASSERT(x) ((void)0)
#include "stb_image_write.h"

#include "jpeg_encoder.hpp"

struct JpegEncoder::Impl {};

JpegEncoder::JpegEncoder(int quality) : quality_(quality), impl_(nullptr) {}
JpegEncoder::~JpegEncoder() = default;

static void stbi_write_to_vec(void* ctx, void* data, int size) {
  auto* v = static_cast<std::vector<unsigned char>*>(ctx);
  auto* p = static_cast<unsigned char*>(data);
  v->insert(v->end(), p, p + size);
}

bool JpegEncoder::encode_rgb888(const uint8_t* rgb, int w, int h,
                                std::vector<unsigned char>& out) {
  return stbi_write_jpg_to_func(
    &stbi_write_to_vec, &out, w, h, 3, rgb, quality_) != 0;
}

static const char kB64[] =
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

void JpegEncoder::base64_append(const std::vector<unsigned char>& in,
                                std::string& out) {
  size_t n = in.size();
  out.reserve(out.size() + ((n + 2) / 3) * 4);
  for (size_t i = 0; i < n; i += 3) {
    uint32_t v = uint32_t(in[i]) << 16;
    if (i + 1 < n) v |= uint32_t(in[i + 1]) << 8;
    if (i + 2 < n) v |= uint32_t(in[i + 2]);
    out.push_back(kB64[(v >> 18) & 0x3F]);
    out.push_back(kB64[(v >> 12) & 0x3F]);
    out.push_back(i + 1 < n ? kB64[(v >> 6) & 0x3F] : '=');
    out.push_back(i + 2 < n ? kB64[v & 0x3F] : '=');
  }
}
