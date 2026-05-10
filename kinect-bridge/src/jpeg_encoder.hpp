#pragma once
#include <cstdint>
#include <string>
#include <vector>

class JpegEncoder {
public:
  explicit JpegEncoder(int quality = 70);
  ~JpegEncoder();

  // RGB888 packed -> JPEG bytes appended to `out`
  bool encode_rgb888(const uint8_t* rgb, int w, int h,
                     std::vector<unsigned char>& out);

  // Append base64-encoded bytes to `out` (no newlines, no padding stripping)
  static void base64_append(const std::vector<unsigned char>& bytes,
                            std::string& out);

private:
  int quality_;
  struct Impl;
  Impl* impl_;
};
