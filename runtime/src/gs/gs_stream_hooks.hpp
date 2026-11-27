#pragma once

// The GS stream seam (ports/ios, PS2_GS_STREAM): GIF data, privileged GS writes, VSYNC and readbacks go to PCSX2's GS,
// which runs on a thread of the same app (the GT4 iOS port's in-app gt4-gs library and its stream client,
// native/gs_stream/gs_stream_client.hpp, GS-STREAM-PROTOCOL 1.3). The same places as that port's hooks in its copy of
// the ps2-web-recomp runtime (scripts/prepare_external_vulkan.py, prepare_perf_runtime.py). Without PS2_GS_STREAM every
// hook is an inline no-op and on() is false, so other builds are unchanged.

#include <cstdint>

#if defined(PS2_GS_STREAM)
#include "gs_stream_client.hpp"
#endif

namespace ps2::gss {

#if defined(PS2_GS_STREAM)
inline bool on() { return gt4::gs_stream::stream_renderer(); }
inline bool gif(int path, const std::uint8_t *data, std::uint32_t qwc) { return gt4::gs_stream::on_gif_render(path, data, qwc); }
inline void privileged(std::uint32_t address, std::uint64_t value) { gt4::gs_stream::on_privileged_write(address, value); }
inline bool read_fifo(std::uint8_t *data, std::uint32_t qwords) { return gt4::gs_stream::read_fifo(data, qwords); }
inline void vsync(bool odd_field) { gt4::gs_stream::on_vsync(odd_field); }
inline void gs_reset() { gt4::gs_stream::on_gs_reset(); }
inline void gif_reset() { gt4::gs_stream::on_gif_reset(); }
inline void set_gs_crt(std::uint32_t interlace, std::uint32_t mode, std::uint32_t field) { gt4::gs_stream::on_set_gs_crt(interlace, mode, field); }
// The size of the picture in pixels: PCSX2's GS draws into a surface of this size (640x480 until told).
inline bool attach(std::uint64_t window, std::uint32_t width, std::uint32_t height) { return gt4::gs_stream::attach_window(window, width, height); }
inline void resize(std::uint32_t width, std::uint32_t height) { gt4::gs_stream::resize_window(width, height); }
#else
inline bool on() { return false; }
inline bool gif(int, const std::uint8_t *, std::uint32_t) { return false; }
inline void privileged(std::uint32_t, std::uint64_t) {}
inline bool read_fifo(std::uint8_t *, std::uint32_t) { return false; }
inline void vsync(bool) {}
inline void gs_reset() {}
inline void gif_reset() {}
inline void set_gs_crt(std::uint32_t, std::uint32_t, std::uint32_t) {}
inline bool attach(std::uint64_t, std::uint32_t, std::uint32_t) { return false; }
inline void resize(std::uint32_t, std::uint32_t) {}
#endif

}  // namespace ps2::gss
