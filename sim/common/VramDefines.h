#ifndef VRAM_DEFINES_H
#define VRAM_DEFINES_H

#include <cstdint>
#include <cstdlib>
#include <cstring>

// Screen Dimensions
const int VRAM_WIDTH = 320;
const int VRAM_HEIGHT = 240;
const int VRAM_PIXEL_COUNT = VRAM_WIDTH * VRAM_HEIGHT;
const int VRAM_SIZE_BYTES = VRAM_PIXEL_COUNT * 4; // 32-bit ARGB

// Shared Memory Configuration
// The object name defaults to SHM_NAME_DEFAULT, which every simulator on the
// machine would share -- across worktrees and clones too -- and the creator
// zeroes the object at start, so two concurrent runs wipe each other's
// framebuffer. Set RV32I_SHM_NAME to give a run its own object; runner.py's
// regression suite and the VRAM tool test do this. The headless simulator and
// the display viewer (sim/display) must agree on the name to see each other.
const char* const SHM_NAME_DEFAULT = "/rv32i_vram_shm";
const char* const SHM_NAME_ENV = "RV32I_SHM_NAME";

// The name to use for this process: RV32I_SHM_NAME if set and non-empty, else
// SHM_NAME_DEFAULT. Returns nullptr if the variable is set to something that is
// not a portable POSIX shm name ("/" then 1..254 chars, no further "/"); the
// caller must fail rather than fall back, or a typo would silently put the run
// back on the shared default.
inline const char* shm_name() {
    const char* env = std::getenv(SHM_NAME_ENV);
    if (env == nullptr || env[0] == '\0') return SHM_NAME_DEFAULT;
    size_t n = std::strlen(env);
    if (env[0] != '/' || n < 2 || n > 255 || std::strchr(env + 1, '/') != nullptr) return nullptr;
    return env;
}
// Total size: VRAM Buffer + Control Flags
// Layout:
// [0 ... VRAM_SIZE_BYTES-1] : Pixel Data
// [VRAM_SIZE_BYTES]         : refresh_ready (uint32_t)
const int SHM_TOTAL_SIZE = VRAM_SIZE_BYTES + sizeof(uint32_t);

// Flag Offsets
const int OFFSET_REFRESH_FLAG = VRAM_SIZE_BYTES;

#endif // VRAM_DEFINES_H
