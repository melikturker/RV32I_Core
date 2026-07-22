#include <iostream>
#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <cstring>
#include <cstdlib>
#include "svdpi.h"
#include "common/VramDefines.h"
#include "common/SharedMemory.h"

// PNG writer: this TU is the single place the stb implementation is compiled.
// sim_vram_dpi.cpp links into every simulator binary (headless/gui/coverage),
// so dump_vram_png() below is available to all of them.
#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "common/stb_image_write.h"

// Global pointer for DPI function to access
static uint32_t* g_vram_buffer = nullptr;
static volatile uint32_t* g_refresh_flag = nullptr;

// Function to link the global pointer from sim_headless.cpp
extern "C" void setup_dpi_vram(uint32_t* vram, volatile uint32_t* refresh) {
    g_vram_buffer = vram;
    g_refresh_flag = refresh;
}

// Dump the current VRAM framebuffer (320x240 ARGB8888) as an RGB PNG.
// Alpha is dropped and pixels are written opaque, so apps that store colors as
// 0x00RRGGBB still produce a visible image. Returns true on success.
extern "C" bool dump_vram_png(const char* path) {
    if (!g_vram_buffer || !path) return false;

    const int W = VRAM_WIDTH;
    const int H = VRAM_HEIGHT;
    unsigned char* rgb = (unsigned char*)malloc((size_t)W * H * 3);
    if (!rgb) return false;

    for (int i = 0; i < W * H; i++) {
        uint32_t px = g_vram_buffer[i];   // 0xAARRGGBB
        rgb[i * 3 + 0] = (px >> 16) & 0xFF; // R
        rgb[i * 3 + 1] = (px >> 8) & 0xFF;  // G
        rgb[i * 3 + 2] = px & 0xFF;         // B
    }

    int ok = stbi_write_png(path, W, H, 3, rgb, W * 3);
    free(rgb);
    return ok != 0;
}

// DPI Export Implementation
extern "C" void dpi_vram_write(int address, int data) {
    // Address is byte address. Convert to word index.
    // Base is 0x8000.
    uint32_t offset = address - 0x8000;

    // Check range: only the pixel region is a valid framebuffer write. Bounding
    // by SHM_TOTAL_SIZE (= VRAM_SIZE_BYTES + 4) let a store to 0x53000
    // (offset == VRAM_SIZE_BYTES) spill onto g_vram_buffer[76800], which is the
    // refresh-flag word in shared memory. Bound by the pixel bytes only.
    if (offset < (uint32_t)VRAM_SIZE_BYTES) {
         // Direct Write (Zero Copy!)
         if (g_vram_buffer) {
             g_vram_buffer[offset >> 2] = data;
         }
    } else if (address == 0x54000) { // REFRESH_REG
         if (g_refresh_flag) {
             *g_refresh_flag = 1;
         }
    } else if (address == 0x60000) { // DEBUG PRINT REG
         std::cout << "[ASM DEBUG] Val: " << std::dec << data << std::endl;
    }
}
