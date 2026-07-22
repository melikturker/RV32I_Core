#include <verilated.h>
#include "VSoC.h"
#include "VSoC.h"
#include "VSoC___024root.h"
#include "VSoC_SoC.h"
#include "VSoC_Video_Mem.h"
#include <SDL2/SDL.h>
#include <iostream>
#include <fstream>
#include <string>
#include <cstdio>
#include <ctime>
#include <sys/stat.h>

// Constants
const int WIDTH = 320;
const int HEIGHT = 240;
const int SCALE = 2; // Window scaling

// Global Simulation Time
vluint64_t main_time = 0;

double sc_time_stamp() {
    return main_time;
}

// DPI Setup Function from sim_vram_dpi.cpp
extern "C" void setup_dpi_vram(uint32_t* vram, volatile uint32_t* refresh);
// VRAM PNG dump from sim_vram_dpi.cpp
extern "C" bool dump_vram_png(const char* path);

// Build "logs/screenshots/<prefix>_<timestamp>.png", creating the dir tree.
static std::string timestamped_screenshot_path(const char* prefix) {
    mkdir("logs", 0777);
    mkdir("logs/screenshots", 0777);
    time_t t = time(nullptr);
    char ts[32];
    strftime(ts, sizeof(ts), "%Y%m%d_%H%M%S", localtime(&t));
    char path[256];
    snprintf(path, sizeof(path), "logs/screenshots/%s_%s.png", prefix, ts);
    return std::string(path);
}

int main(int argc, char** argv) {
    // 1. Initialize Verilator
    Verilated::commandArgs(argc, argv);
    Verilated::traceEverOn(true);

    // 2. Initialize Model
    VSoC* top = new VSoC;

    // VRAM Buffer for DPI
    uint32_t* vram_buffer = new uint32_t[WIDTH * HEIGHT];
    // Clear VRAM
    for(int i=0; i<WIDTH*HEIGHT; i++) vram_buffer[i] = 0;

    // Setup DPI (Connect C++ buffer to Verilog DPI calls)
    // We pass the pointer to the Refresh flag inside Verilator model as well
    setup_dpi_vram(vram_buffer, &top->rootp->SoC->video_mem_inst->refresh_frame);

    // 3. Initialize SDL
    if (SDL_Init(SDL_INIT_VIDEO) < 0) {
        std::cerr << "SDL Init Failed: " << SDL_GetError() << std::endl;
        return 1;
    }

    SDL_Window* window = SDL_CreateWindow(
        "RV32I Verilator Core",
        SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
        WIDTH * SCALE, HEIGHT * SCALE,
        SDL_WINDOW_SHOWN
    );
    if (!window) {
        std::cerr << "SDL Window Creation Failed: " << SDL_GetError() << std::endl;
        return 1;
    }

    SDL_Renderer* renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED);
    if (!renderer) {
        std::cerr << "SDL Renderer Failed: " << SDL_GetError() << std::endl;
        return 1;
    }

    // Clear to black and present immediately. Without this, a program that
    // never writes VRAM leaves the freshly created window showing stale
    // compositor garbage until (if ever) the first frame refresh arrives.
    SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255);
    SDL_RenderClear(renderer);
    SDL_RenderPresent(renderer);

    SDL_Texture* texture = SDL_CreateTexture(
        renderer,
        SDL_PIXELFORMAT_ARGB8888,
        SDL_TEXTUREACCESS_STREAMING,
        WIDTH, HEIGHT
    );
    if (!texture) {
        std::cerr << "SDL Texture Failed: " << SDL_GetError() << std::endl;
        return 1;
    }

    // Pixel Buffer
    uint32_t* pixels = new uint32_t[WIDTH * HEIGHT];

    // 4. Simulation Loop
    bool quit = false;
    SDL_Event e;
    
    // Load Application Hex (handled by Verilog $readmemh in I_mem typically)
    
    // Check for +TEST_ENABLE and +DUMP_VRAM=<path> plusargs
    bool test_enabled = false;
    std::string dump_vram_path = "";  // dumped once at program finish if set
    for (int i = 1; i < argc; i++) {
        std::string arg = argv[i];
        if (arg == "+TEST_ENABLE") {
            test_enabled = true;
        } else if (arg.find("+DUMP_VRAM=") == 0) {
            dump_vram_path = arg.substr(std::string("+DUMP_VRAM=").size());
        }
    }
    
    if (test_enabled) {
        std::cout << "[SIM] Test mode enabled (perf monitoring + dumps)" << std::endl;
        top->test_enable = 1;
    } else {
        top->test_enable = 0;
    }
    
    std::cout << "Starting Simulation Loop..." << std::endl;
    if (!dump_vram_path.empty())
        std::cout << "[GUI] Will dump VRAM to " << dump_vram_path << " at program finish." << std::endl;
    std::cout << "[GUI] Press 'S' to save a screenshot to logs/screenshots/." << std::endl;

    bool dumped_on_finish = false;

    while (!Verilated::gotFinish() && !quit) {
        // if (main_time < 10) std::cout << "Cycle: " << main_time << std::endl;

        // Handle SDL Events (only check every 10000 cycles to reduce overhead)
        if (main_time % 10000 == 0) {
            while (SDL_PollEvent(&e) != 0) {
                if (e.type == SDL_QUIT) {
                    quit = true;
                } else if (e.type == SDL_KEYDOWN && e.key.keysym.sym == SDLK_s) {
                    // 'S' -> save a timestamped screenshot of the current frame.
                    std::string shot = timestamped_screenshot_path("gui");
                    if (dump_vram_png(shot.c_str()))
                        std::cout << "[GUI] Screenshot saved: " << shot << std::endl;
                    else
                        std::cerr << "[GUI] Screenshot failed." << std::endl;
                }
            }
        }

        // Toggle Clock
        top->clk = 1;
        top->eval();
        main_time++;

        top->clk = 0;
        top->eval();
        main_time++;
        
        // Reset logic (First 10 cycles)
        if (main_time < 20) top->rst = 1; else top->rst = 0; // Active High Reset (if(rst) ... in Verilog) 
        // Checking Core.v: input clk, rst; 
        // Usually rst is Active Low if logical (checks Core.v line 56: if(!rst) ...).
        // Yes, !rst implies Active Low. So 0 = Reset, 1 = Run.

        // Check Refresh Signal (We need to map this or just poll VRAM)
        // Since we have direct VRAM access, we can render every frame (or every N cycles).
        // Rendering every cycle is too slow (SDL overhead).
        // Let's render every 100,000 cycles (approx 320x240 pixels written).
        
        // Check Refresh Signal from Video_Mem
        // Path: top->rootp->Core->D_mem->vram_inst->refresh_frame
        if (top->rootp->SoC->video_mem_inst->refresh_frame == 1) {
            
            // Direct VRAM Access
            // const uint32_t* vram_ptr = &top->rootp->SoC->video_mem_inst->VRAM[0];
            
            // Debug log disabled for performance
            // std::cout << "[Visualizer] Frame Refresh Triggered at Cycle: " << main_time << std::endl;
             
             // Update Texture directly from VRAM pointer
             SDL_UpdateTexture(texture, NULL, (void*)vram_buffer, WIDTH * 4);
             
             SDL_RenderClear(renderer);
             SDL_RenderCopy(renderer, texture, NULL, NULL);
             SDL_RenderPresent(renderer);
             
             // Acknowledge/Reset the flag
             top->rootp->SoC->video_mem_inst->refresh_frame = 0;
        }

        // On EBREAK, dump the final framebuffer once (if +DUMP_VRAM was given).
        // The window stays open so the user can keep viewing / press 'S'.
        if (!dumped_on_finish && !dump_vram_path.empty() && top->program_finished) {
            if (dump_vram_png(dump_vram_path.c_str()))
                std::cout << "[GUI] VRAM screenshot saved: " << dump_vram_path << std::endl;
            else
                std::cerr << "[GUI] VRAM screenshot failed." << std::endl;
            dumped_on_finish = true;
        }
    }

    // Fallback: if a dump was requested but the program never hit EBREAK (e.g.
    // the user closed the window on a free-running demo), dump the last frame.
    if (!dump_vram_path.empty() && !dumped_on_finish) {
        if (dump_vram_png(dump_vram_path.c_str()))
            std::cout << "[GUI] VRAM screenshot saved: " << dump_vram_path << std::endl;
    }

    // Cleanup (Performance metrics auto-saved via Verilog final block)
    top->final();
    SDL_DestroyTexture(texture);
    SDL_DestroyRenderer(renderer);
    SDL_DestroyWindow(window);
    SDL_Quit();
    delete top;
    delete[] pixels;

    return 0;
}
