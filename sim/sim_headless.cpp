#include <verilated.h>
#include "VSoC.h"
#include "VSoC___024root.h"
#include "VSoC_SoC.h"
// Explicitly include Core headers to resolve incomplete type for pointers
#ifdef USE_CORE2
    #include "VSoC_Core2.h"
    #include "VSoC_I_mem.h" // Needed for Core2->I_mem access
    #include "VSoC_D_mem.h" // Needed for Core2->D_mem access
    #include "VSoC_RF_v2.h" // Needed for Core2->regFile access
#else
    #include "VSoC_Core.h"
    #include "VSoC_I_mem.h"
    #include "VSoC_D_mem.h"
    #include "VSoC_RF.h"
#endif
#include "VSoC_I_mem.h"
#include "VSoC_D_mem.h"
#include "VSoC_Video_Mem.h"
#include "verilated_vcd_c.h"
#include "verilated_cov.h"

#include <iostream>
#include <iomanip>
#include <fstream>
#include <vector>
#include "common/VramDefines.h"
#include "common/SharedMemory.h"

// Constants
// Simulation time limit (in time units, 1 cycle = 10 time units)
const unsigned long long MAX_CYCLES = 5000000;  // 500K cycles for safe testing
vluint64_t main_time = 0;

double sc_time_stamp() {
    return main_time;
}

#include <csignal>

bool stop_simulation = false;

void signal_handler(int signum) {
    stop_simulation = true;
}

// DPI Setup Function from sim_vram_dpi.cpp
extern "C" void setup_dpi_vram(uint32_t* vram, volatile uint32_t* refresh);
// VRAM PNG dump from sim_vram_dpi.cpp
extern "C" bool dump_vram_png(const char* path);
extern "C" uint32_t dpi_vram_dropped_writes();

// D-RAM depth in words, read off the Verilated array itself so it follows
// D_mem.v's DEPTH_WORDS (= ADDR_TOP >> 2) instead of a hand-copied constant.
// This used to be a literal 512 while the RTL array was 8192 words deep.
template <typename Top>
static uint32_t dmem_words(const Top& top) {
    const auto& mem = top->rootp->SoC->core_inst->D_mem->Memory;
    return sizeof(mem.m_storage) / sizeof(mem.m_storage[0]);
}

int main(int argc, char** argv) {
    // 1. Argument Parsing
    std::string test_file = "";
    std::string vcd_file = "trace.vcd";  // Default VCD filename
    std::string dump_vram_path = "";     // +DUMP_VRAM=<path> target (empty = off)
    bool dump_enabled = false;
    bool trace_enabled = false;
    bool interactive_mode = false;

    for (int i = 1; i < argc; i++) {
        std::string arg = argv[i];
        if (arg.find("+TESTFILE=") == 0) {
            test_file = arg.substr(10);
        } else if (arg.find("+VCD=") == 0) {
            vcd_file = arg.substr(5);
            trace_enabled = true;  // Auto-enable trace if VCD path given
        } else if (arg.find("+DUMP_VRAM=") == 0) {
            dump_vram_path = arg.substr(std::string("+DUMP_VRAM=").size());
        } else if (arg == "+DUMP") {
            dump_enabled = true;
        } else if (arg == "+TRACE") {
            trace_enabled = true;
        } else if (arg == "+INTERACTIVE") {
            interactive_mode = true;
        }
    }
    
    // ... (lines 40-101 are mostly same, just signal handler setup)

    if (interactive_mode) {
        std::signal(SIGINT, signal_handler);
        std::cout << "Interactive Mode: Running until Ctrl+C..." << std::endl;
    }

    if (test_file.empty()) {
        std::cerr << "Error: No +TESTFILE provided" << std::endl;
        return 1;
    }

    std::cout << "Starting Headless Simulation... (Waveform: " << (trace_enabled ? "ON" : "OFF") << ")" << std::endl;

    // 2. Initialize Shared Memory
    const char* vram_shm_name = shm_name();
    if (vram_shm_name == nullptr) {
        std::cerr << "Error: " << SHM_NAME_ENV << " must be '/' followed by 1-254 characters "
                  << "with no further '/', got '" << std::getenv(SHM_NAME_ENV) << "'" << std::endl;
        return 1;
    }
    SharedMemory shm_vram(vram_shm_name, SHM_TOTAL_SIZE);
    if (!shm_vram.create()) {
        std::cerr << "Failed to create Shared Memory! Running without display output." << std::endl;
    } else {
        std::cout << "Shared Memory VRAM created (" << vram_shm_name << ")." << std::endl;
    }

    uint32_t* vram_buffer = nullptr;
    volatile uint32_t* refresh_flag = nullptr;
    if (shm_vram.getPtr() != MAP_FAILED) {
        uint8_t* base_ptr = static_cast<uint8_t*>(shm_vram.getPtr());
        vram_buffer = reinterpret_cast<uint32_t*>(base_ptr);
        refresh_flag = reinterpret_cast<volatile uint32_t*>(base_ptr + OFFSET_REFRESH_FLAG);
        
        // Initialize DPI pointers
        setup_dpi_vram(vram_buffer, refresh_flag);
    }

    // 3. Setup Verilator
    Verilated::commandArgs(argc, argv);
    
    // Enable tracing if trace mode is enabled
    if (trace_enabled) {
        Verilated::traceEverOn(true);
    }
    
    // 3. Instantiate DUT
    VSoC* top = new VSoC;

    // Check for performance monitoring flag
    bool test_enabled = false;
    for (int i = 1; i < argc; i++) {
        std::string arg = argv[i];
        if (arg.find("+TEST_ENABLE") == 0) {
            test_enabled = true;
            break;
        }
    }
    
    if (test_enabled) {
        top->test_enable = 1;
        std::cout << "[SIM] Test mode enabled (perf monitoring + dumps)" << std::endl;
    } else {
        top->test_enable = 0;
    }

    // 4. Trace Setup
#if VM_TRACE
    VerilatedVcdC* tfp = nullptr;
    if (trace_enabled) {
        tfp = new VerilatedVcdC;
        top->trace(tfp, 99);
        tfp->open(vcd_file.c_str());
        std::cout << "[SIM] VCD trace enabled: " << vcd_file << std::endl;
    }
#endif

    // 5. Load Memory
    std::cout << "Loading I_mem from: " << test_file << std::endl;
    std::ifstream file(test_file);
    if (!file.is_open()) {
        std::cerr << "Error: Could not open hex file" << std::endl;
        return 1;
    }
    
    std::string line;
    int addr = 0;
    while (std::getline(file, line) && addr < 1024) { 
        try {
            uint32_t instr = std::stoul(line, nullptr, 16);
            top->rootp->SoC->core_inst->I_mem->Imem[addr] = instr;
            addr++;
        } catch (...) {}
    }
    file.close();

    // 6. Simulation Loop
    top->clk = 0;
    top->rst = 1; 

    bool finished = false;

    // Condition: 
    // If interactive: stop only on SIGINT or finish
    // If not interactive: stop on MAX_CYCLES or finish
    while (!Verilated::gotFinish() && !finished && !stop_simulation) {
        if (!interactive_mode && main_time >= MAX_CYCLES) break;

        if (main_time > 10) top->rst = 0; 
        
        if ((main_time % 5) == 0) top->clk = !top->clk; 

        top->eval();

        if (top->program_finished) {
            std::cout << "[SIM] EBREAK detected at Cycle " << main_time << std::endl;
            finished = true;
        }

#if VM_TRACE
        if (trace_enabled) tfp->dump(main_time);
#endif

        // --- VRAM Update Logic using Shared Memory ---
        // --- VRAM Update Logic (Legacy Copy Removed) ---
        // DPI-C handles writes instantly. We just clear the Verilog flag if set.
        bool new_frame = false;
        if (top->rootp->SoC->video_mem_inst->refresh_frame == 1) {
             top->rootp->SoC->video_mem_inst->refresh_frame = 0;
             new_frame = true;
        }
        
        main_time++;

        // --- Performance Reporting ---
        static auto last_time = std::chrono::steady_clock::now();
        static uint64_t last_cycles = 0;
        static int frames = 0;
        static uint64_t total_cycles_per_sec = 0;
        static uint64_t frame_count_per_sec = 0;

        if (new_frame) {
            frames++;
            // Calculate cycles since last frame for statistics? 
            // Better to just average over a second.
        }

        auto now = std::chrono::steady_clock::now();
        if (std::chrono::duration_cast<std::chrono::seconds>(now - last_time).count() >= 1) {
            double duration = std::chrono::duration<double>(now - last_time).count();
            uint64_t cycles = main_time - last_cycles;
            double khz = (cycles / duration) / 1000.0;
            double fps = frames / duration;
            double cycles_per_frame = (frames > 0) ? (double)cycles / frames : 0.0;
            
            std::cout << "[Sim Speed] " << std::fixed << std::setprecision(2) << khz << " KHz (" 
                      << (khz/1000.0) << " MHz) | " 
                      << "Simulated FPS: " << fps << " | "
                      << "Cycles/Frame: " << (uint64_t)cycles_per_frame << std::endl;
            
            last_time = now;
            last_cycles = main_time;
            frames = 0;
        }
    }

    // === VRAM SCREENSHOT DUMP ===
    // On program_finished (EBREAK) the framebuffer holds the final rendered
    // state; write it out as PNG if +DUMP_VRAM=<path> was given.
    if (!dump_vram_path.empty()) {
        if (dump_vram_png(dump_vram_path.c_str())) {
            std::cout << "[SIM] VRAM screenshot saved: " << dump_vram_path << std::endl;
        } else {
            std::cerr << "[SIM] VRAM screenshot failed (no framebuffer or write error)." << std::endl;
        }
    }

    // === SIGNATURE-BASED TEST VALIDATION ===
    // Check register x31 (rf[31]) for signature:
    // 0xAA = Success
    // 0xFF = Failure
    
    bool signature_valid = true;  
    bool signature_found = false;
    
    if (test_enabled) {
        // x31 is at index 31 in regfile
        uint32_t x31_val = top->rootp->SoC->core_inst->regFile->rf[31];
        
        if (x31_val == 0xAA) {
            signature_found = true;
            signature_valid = true;
            std::cout << "[TEST] Register Signature VALID (x31 = 0xAA)" << std::endl;
        } else if (x31_val == 0xFF) {
            signature_found = true;
            signature_valid = false;
            std::cout << "[TEST] Register Signature FAILED (x31 = 0xFF)" << std::endl;
        } else {
            // Fallback: Check memory address 0x400 (legacy)
            const uint32_t SIGNATURE_ADDR = 0x400;
            const uint32_t SIGNATURE_MAGIC = 0xFACECAFE;
            uint32_t word_addr = SIGNATURE_ADDR >> 2;
            
            if (word_addr < dmem_words(top)) {
                uint32_t signature_value = top->rootp->SoC->core_inst->D_mem->Memory[word_addr];
                if (signature_value != 0) {
                    signature_found = true;
                    if (signature_value == SIGNATURE_MAGIC) {
                        signature_valid = true;
                        std::cout << "[TEST] Memory Signature VALID (0x400 = 0xFACECAFE)" << std::endl;
                    } else {
                        signature_valid = false;
                        std::cout << "[TEST] Memory Signature MISMATCH (0x400)" << std::endl;
                    }
                }
            }
        }
        
        // STRICT MODE: If test_enabled is on, we MUST find a valid signature
        if (!signature_found) {
            std::cout << "[TEST] FAILED: No signature found (Simulation Timeout or Early Exit)" << std::endl;
            signature_valid = false;
        }
    }
    
    if (dump_enabled) {
        // ... (Register dump logic - kept same)
        std::ofstream dmem_file("dmem_dump.txt");
         if (dmem_file.is_open()) {
             // Only the first 2 KiB of D-RAM is dumped; that is a size choice
             // for a human-readable file, not the memory's depth.
             for (int addr = 0; addr < 2048; addr += 4) {
                  uint32_t word_addr = addr >> 2;
                  if (word_addr >= dmem_words(top)) break;
                  uint32_t val = top->rootp->SoC->core_inst->D_mem->Memory[word_addr];
                  dmem_file << "M[" << std::dec << addr << "]: " << std::hex << std::setw(8) << std::setfill('0') << val << std::endl;
             }
             dmem_file.close();
         }
    }

#if VM_TRACE
    if (trace_enabled) {
        tfp->close();
    }
#endif

#if VM_COVERAGE
    Verilated::mkdir("logs");
    VerilatedCov::write("logs/coverage.dat");
#endif

    top->final();
    
    // Printed on every path, zero included and before the test-mode returns
    // below, so a test can tell "none dropped" apart from "report missing".
    std::cout << "[VRAM] " << dpi_vram_dropped_writes()
              << " out-of-range store(s) dropped" << std::endl;

    // === FINAL EXIT CODE LOGIC ===
    // If test mode is enabled, we require signature_valid == true (which requires signature_found == true)
    if (test_enabled) {
        if (signature_valid && signature_found) {
            std::cout << "[SIM] Final Result: PASSED" << std::endl;
            delete top;
            return 0;
        } else {
            std::cout << "[SIM] Final Result: FAILED (Signature mismatch or not found)" << std::endl;
            delete top;
            return 1;
        }
    }

    // Default for non-test runs (e.g. demos)
    std::cout << "Simulation finished" << std::endl;
    delete top;
    return 0;
}
