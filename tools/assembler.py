import sys
import re

# Minimal RISC-V Assembler for the Visualization Demo
# Supports: lui, addi, add, sub, slli, sw, lw, li (pseudo), bne, blt, j, jal, ret, xor, andi, srli, ebreak
# Supports: .eqv CONST VAL
# Supports: %hi(VAL), %lo(VAL)
# Supports: Arithmetic expressions in immediates (via eval)

def parse_reg(r):
    r = r.lower().replace(',', '')
    if r.startswith('x'): 
        try:
            return int(r[1:])
        except:
            return 0
    
    abi_map = {
        'zero': 0, 'ra': 1, 'sp': 2, 'gp': 3, 'tp': 4,
        't0': 5, 't1': 6, 't2': 7, 
        's0': 8, 'fp': 8, 's1': 9, 
        'a0': 10, 'a1': 11, 'a2': 12, 'a3': 13, 'a4': 14, 'a5': 15, 'a6': 16, 'a7': 17,
        's2': 18, 's3': 19, 's4': 20, 's5': 21, 's6': 22, 's7': 23, 's8': 24, 's9': 25, 's10': 26, 's11': 27,
        't3': 28, 't4': 29, 't5': 30, 't6': 31
    }
    return abi_map.get(r, 0)

def parse_imm(s, labels=None):
    s = s.strip()
    
    # Context for eval - mapping label names to their addresses
    context = {}
    if labels:
        context.update(labels)
        
    # Handle %hi(...)
    hi_match = re.match(r'%hi\((.*)\)', s)
    if hi_match:
        expr = hi_match.group(1)
        try:
            # If expr is a label name directly, use it from labels dict
            if labels and expr in labels:
                val = labels[expr]
            else:
                val = int(eval(expr, {"__builtins__": None}, context))
            return (val >> 12) & 0xFFFFF
        except Exception as e:
            print(f"Error evaluating %hi: {s} -> {e}")
            return 0
            
    # Handle %lo(...)
    lo_match = re.match(r'%lo\((.*)\)', s)
    if lo_match:
        expr = lo_match.group(1)
        try:
            if labels and expr in labels:
                val = labels[expr]
            else:
                val = int(eval(expr, {"__builtins__": None}, context))
            return val & 0xFFF
        except Exception as e:
            print(f"Error evaluating %lo: {s} -> {e}")
            return 0
    
    # Handle normal expressions
    try:
        if labels and s in labels:
            return labels[s]
        return int(eval(s, {"__builtins__": None}, context))
    except Exception as e:
        # Fallback for simple numeric conversion if eval fails
        try:
            return int(s, 0)
        except:
            return 0

def to_hex(val, bits):
    return val & ((1 << bits) - 1)

def assemble(input_file, output_file):
    # Helper function to recursively process includes
    def read_file_with_includes(filename, base_dir=None):
        """Recursively read file and process .include directives"""
        import os
        
        # Determine the actual root of the project (assuming we are in tools/ or similar)
        # We'll use the current working directory as a fallback root
        project_root = os.getcwd()

        if base_dir is None:
            base_dir = os.path.dirname(os.path.abspath(filename))
        
        result_lines = []
        
        # Try to find the file:
        # 1. As absolute path
        # 2. Relative to base_dir
        # 3. Relative to project_root
        target_path = filename
        if not os.path.isabs(target_path):
            path_options = [
                os.path.join(base_dir, target_path),
                os.path.join(project_root, target_path)
            ]
            for p in path_options:
                if os.path.exists(p):
                    target_path = p
                    break
        
        try:
            with open(target_path, 'r') as f:
                for line in f:
                    stripped = line.strip()
                    if stripped.startswith('.include'):
                        import re
                        match = re.match(r'\.include\s+"([^"]+)"', stripped)
                        if match:
                            include_path = match.group(1)
                            # Recursively include using the found target_path's dir as new base
                            new_base = os.path.dirname(target_path)
                            result_lines.extend(read_file_with_includes(include_path, new_base))
                        else:
                            print(f"Warning: Invalid .include syntax: {stripped}")
                    else:
                        result_lines.append(line)
        except FileNotFoundError:
            print(f"Error: Could not find included file: {filename} (searched in {base_dir} and {project_root})")
            raise
        return result_lines
    
    
    # Helper function to process macros
    def process_macros(lines):
        """Process .macro/.endm directives and expand macro invocations"""
        macros = {}  # {macro_name: (params, body_lines)}
        result_lines = []
        i = 0
        
        # First pass: collect macro definitions
        while i < len(lines):
            line = lines[i]
            stripped = line.strip()
            
            # Check for .macro directive
            if stripped.startswith('.macro'):
                # Parse: .macro NAME param1, param2, ...
                parts = stripped.split(None, 1)  # Split on first whitespace
                if len(parts) < 2:
                    print(f"Warning: Invalid .macro syntax: {stripped}")
                    i += 1
                    continue
                
                # Parse macro name and parameters
                # Format: .macro NAME param1 param2 ... or .macro NAME param1, param2, ...
                rest = parts[1].strip()
                # First split by whitespace to get name and params
                rest_parts = rest.split()
                if not rest_parts:
                    print(f"Warning: Invalid .macro syntax: {stripped}")
                    i += 1
                    continue
                    
                macro_name = rest_parts[0]
                # Remaining parts are parameters (can be comma-separated or space-separated)
                if len(rest_parts) > 1:
                    params_str = ' '.join(rest_parts[1:])
                    # Split by comma if present, otherwise by whitespace
                    if ',' in params_str:
                        params = [p.strip() for p in params_str.split(',')]
                    else:
                        params = [p.strip() for p in params_str.split()]
                else:
                    params = []
                
                # Collect macro body until .endm
                body_lines = []
                i += 1
                while i < len(lines):
                    body_line = lines[i]
                    if body_line.strip().startswith('.endm'):
                        break
                    body_lines.append(body_line)
                    i += 1
                
                # Store macro definition
                macros[macro_name] = (params, body_lines)
                i += 1  # Skip .endm line
                continue
            
            # Not a macro definition, keep the line
            result_lines.append(line)
            i += 1
        
        # Second pass: expand macro invocations
        expanded_lines = []
        for line in result_lines:
            # Strip comments before processing (both // and #)
            line_no_comment = line.split('//')[0].split('#')[0]
            stripped = line_no_comment.strip()
            words = stripped.split()
            
            # Check if this line is a macro invocation
            if words and words[0] in macros:
                macro_name = words[0]
                params, body = macros[macro_name]
                
                # Parse arguments: macro_name arg1, arg2, ...
                args = []
                if len(words) > 1:
                    # Join the rest and split by comma
                    arg_str = ' '.join(words[1:])
                    args = [a.strip() for a in arg_str.split(',')]
                
                # Expand macro body with parameter substitution
                for body_line in body:
                    expanded_line = body_line
                    # Replace each parameter with its argument
                    for param, arg in zip(params, args):
                        # Use \param syntax for parameter substitution
                        expanded_line = expanded_line.replace(f'\\{param}', arg)
                    expanded_lines.append(expanded_line)
            else:
                # Not a macro invocation, keep as-is (preserve original line with comments)
                expanded_lines.append(line)
        
        return expanded_lines
    
    # Helper for pseudo-op expansion (3-operand math)
    def expand_pseudo_ops(lines):
        result = []
        # Default math mode
        math_mode = "fast" 
        
        def is_reg(s):
            s = s.lower().strip()
            return s.startswith('x') or s in ['zero', 'ra', 'sp', 'gp', 'tp', 't0', 't1', 't2', 's0', 'fp', 's1', 'a0', 'a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'a7', 's2', 's3', 's4', 's5', 's6', 's7', 's8', 's9', 's10', 's11', 't3', 't4', 't5', 't6']

        for line in lines:
            # Preserve original line if it's a comment or empty
            comment_split = line.split('#', 1)
            clean_part = comment_split[0].split('//', 1)[0]
            stripped = clean_part.strip()
            
            if not stripped:
                result.append(line)
                continue

            # Handle .math_mode directive
            if stripped.startswith('.math_mode'):
                parts = stripped.split()
                if len(parts) > 1:
                    math_mode = parts[1].lower()
                result.append(line) 
                continue
            
            # Handle labels: "label: instr"
            prefix = ""
            instr_to_expand = clean_part
            if ':' in clean_part:
                idx = clean_part.find(':')
                prefix = clean_part[:idx+1]
                instr_to_expand = clean_part[idx+1:].strip()
                if not instr_to_expand:
                    result.append(prefix)
                    continue

            parts = instr_to_expand.replace(',', ' ').split()
            if not parts:
                if prefix: result.append(prefix)
                continue
                
            op = parts[0].lower()
            
            # Suffix for math
            suffix = "_naive" if math_mode == "naive" else ("_booth" if math_mode == "booth" else "_fast")
            
            def expand_li(rd, val_str, prefix=""):
                try:
                    val = int(val_str, 0)
                    if -2048 <= val <= 2047:
                        return [f"{prefix} addi {rd}, x0, {val}"]
                    else:
                        return [
                            f"{prefix} lui {rd}, %hi({val})",
                            f"    addi {rd}, {rd}, %lo({val})"
                        ]
                except ValueError:
                    return [
                        f"{prefix} lui {rd}, %hi({val_str})",
                        f"    addi {rd}, {rd}, %lo({val_str})"
                    ]

            def expand_mv(rd, rs, prefix=""):
                return [f"{prefix} addi {rd}, {rs}, 0"]

            if op in ['mul', 'div', 'mod', 'pow'] and len(parts) >= 4:
                rd, rs1, rs2 = parts[1], parts[2], parts[3]
                if op == 'mul': target = f"__mul{suffix}"
                elif op == 'pow': target = f"__pow{suffix}"
                elif op == 'div': target = f"__div{suffix}"
                elif op == 'mod': target = f"__mod{suffix}"
                
                if prefix: result.append(prefix)
                
                # Expand a0 = rs1
                if is_reg(rs1):
                    result.extend(expand_mv("a0", rs1))
                else:
                    result.extend(expand_li("a0", rs1))
                
                # Expand a1 = rs2
                if is_reg(rs2):
                    result.extend(expand_mv("a1", rs2))
                else:
                    result.extend(expand_li("a1", rs2))
                
                result.append(f"    jal ra, {target}")
                result.extend(expand_mv(rd, "a0"))
                
            elif op in ['muli', 'divi', 'modi', 'powi'] and len(parts) >= 4:
                rd, rs1, imm = parts[1], parts[2], parts[3]
                if op == 'muli': target = f"__mul{suffix}"
                elif op == 'powi': target = f"__pow{suffix}"
                elif op == 'divi': target = f"__div{suffix}"
                elif op == 'modi': target = f"__mod{suffix}"
                if prefix: result.append(prefix)
                
                # Expand a0 = rs1
                if is_reg(rs1):
                    result.extend(expand_mv("a0", rs1))
                else:
                    result.extend(expand_li("a0", rs1))
                
                # Expand a1 = imm
                result.extend(expand_li("a1", imm))
                
                result.append(f"    jal ra, {target}")
                result.extend(expand_mv(rd, "a0"))

            elif op == 'li' and len(parts) >= 3:
                result.extend(expand_li(parts[1], parts[2], prefix))
            elif op == 'mv' and len(parts) >= 3:
                result.extend(expand_mv(parts[1], parts[2], prefix))
            elif op == 'not' and len(parts) >= 3:
                result.append(f"{prefix} xori {parts[1]}, {parts[2]}, -1")
            elif op == 'neg' and len(parts) >= 3:
                result.append(f"{prefix} sub {parts[1]}, x0, {parts[2]}")
            elif op == 'j' and len(parts) >= 2:
                result.append(f"{prefix} jal x0, {parts[1]}")
            elif op == 'ret':
                result.append(f"{prefix} jalr x0, x1, 0")
            elif op == 'nop':
                result.append(f"{prefix} addi x0, x0, 0")
            elif op == 'bnez' and len(parts) >= 3:
                result.append(f"{prefix} bne {parts[1]}, x0, {parts[2]}")
            elif op == 'beqz' and len(parts) >= 3:
                result.append(f"{prefix} beq {parts[1]}, x0, {parts[2]}")
            elif op == 'bgt' and len(parts) >= 4:
                result.append(f"{prefix} blt {parts[2]}, {parts[1]}, {parts[3]}")
            elif op == 'ble' and len(parts) >= 4:
                result.append(f"{prefix} bge {parts[2]}, {parts[1]}, {parts[3]}")
            elif op == 'bgtu' and len(parts) >= 4:
                result.append(f"{prefix} bltu {parts[2]}, {parts[1]}, {parts[3]}")
            elif op == 'bleu' and len(parts) >= 4:
                result.append(f"{prefix} bgeu {parts[2]}, {parts[1]}, {parts[3]}")
            else:
                if prefix:
                    result.append(prefix + " " + instr_to_expand)
                else:
                    result.append(line)
        return result

    # Read input file with includes processed
    lines = read_file_with_includes(input_file)
    
    # Process macros
    lines = process_macros(lines)
    
    # Expand pseudo-ops (like 3-operand math)
    lines = expand_pseudo_ops(lines)

    labels = {}
    constants = {}
    clean_lines = []
    
    # Pass 1: Find Labels, Constants, and Clean
    pc = 0
    for line in lines:
        # Remove both // and # comments
        line = line.split('//')[0].split('#')[0].strip()
        if not line: continue
        
        # Handle .eqv constants
        if line.startswith('.eqv'):
            parts = line.split()
            if len(parts) >= 3:
                name = parts[1].replace(',', '')
                val = " ".join(parts[2:])
                constants[name] = val
            continue

        # Substitute constants
        for name, val in constants.items():
            if name in line:
                 line = line.replace(name, val)

        # Handle labels before or on the same line as an instruction/directive
        if ':' in line:
            label, rest = line.split(':', 1)
            labels[label.strip()] = pc
            line = rest.strip()
        
        if not line: continue

        if line.startswith('.'):
            parts = line.replace(',', ' ').split()
            directive = parts[0].lower()
            if directive == '.word':
                clean_lines.append((pc, line))
                pc += 4 * (len(parts) - 1)
            elif directive == '.fill':
                # .fill count, size, value
                count = int(parts[1], 0)
                size = int(parts[2], 0)
                clean_lines.append((pc, line))
                pc += count * size
            elif directive == '.byte':
                clean_lines.append((pc, line))
                pc += (len(parts) - 1)
            elif directive == '.half':
                clean_lines.append((pc, line))
                pc += 2 * (len(parts) - 1)
            elif directive == '.align':
                align_pow = int(parts[1], 0)
                align = 1 << align_pow
                pc = (pc + align - 1) & ~(align - 1)
            # Other directives don't increment PC
            continue
        
        clean_lines.append((pc, line))
        pc += 4

    # Pass 2: Assemble
    hex_output = []
    
    for pc, line in clean_lines:
        parts = line.replace(',', ' ').split()
        if not parts: continue
        op = parts[0]
        mach_code = 0
        
        try:
            # --- DIRECTIVES (Data Generation) ---
            if op.startswith('.'):
                if op == '.word':
                    for val_str in parts[1:]:
                        val = parse_imm(val_str, labels)
                        hex_output.append(f"{val & 0xFFFFFFFF:08x}")
                elif op == '.fill':
                    count = int(parts[1], 0)
                    size = int(parts[2], 0)
                    val = int(parts[3], 0)
                    # Generate hex words (our memory is word-addressed in hex file)
                    # This is a bit tricky if size < 4, but for now we assume 32-bit words if size=4
                    # or packed bytes if we had a more complex generator.
                    # For simplicity, we assume .fill is used for declaring buffers/arrays.
                    for _ in range(count):
                        if size == 4:
                            hex_output.append(f"{val & 0xFFFFFFFF:08x}")
                        elif size == 1:
                            # Pack 4 bytes into a word (simple version)
                            pass # Implementation omitted for brevity or handled by 4-byte rule
                elif op == '.byte':
                    # Simplified: treat each byte as a word for now or pack them
                    for val_str in parts[1:]:
                        val = parse_imm(val_str, labels)
                        hex_output.append(f"{val & 0xFF:02x}") # Not technically correct for 32-bit hex file
                continue

            # Standard Instructions continue here...
            if op == 'addi': 
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                imm = parse_imm(parts[3], labels)
                mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x13
                
            elif op == 'add':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0 << 25) | (rs2 << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x33

            elif op == 'sw':
                # sw rs2, imm(rs1) OR sw rs2, offset(rs1)
                rs2 = parse_reg(parts[1])
                offset_str = parts[2]
                
                # Regex for offset(base)
                match = re.match(r'(.+)\((.+)\)', offset_str)

                if match:
                    imm = parse_imm(match.group(1), labels)
                    rs1 = parse_reg(match.group(2))
                    imm11_5 = (imm >> 5) & 0x7F
                    imm4_0 = imm & 0x1F
                    mach_code = (imm11_5 << 25) | (rs2 << 20) | (rs1 << 15) | (2 << 12) | (imm4_0 << 7) | 0x23

            elif op == 'lw':
                rd = parse_reg(parts[1])
                offset_str = parts[2]
                match = re.match(r'(.+)\((.+)\)', offset_str)
                if match:
                    imm = parse_imm(match.group(1), labels)
                    rs1 = parse_reg(match.group(2))
                    mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (2 << 12) | (rd << 7) | 0x03

            elif op == 'slli':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                shamt = parse_imm(parts[3], labels)
                mach_code = (0 << 25) | (shamt << 20) | (rs1 << 15) | (1 << 12) | (rd << 7) | 0x13
            
            elif op == 'srli':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                shamt = parse_imm(parts[3], labels)
                mach_code = (0 << 25) | (shamt << 20) | (rs1 << 15) | (5 << 12) | (rd << 7) | 0x13
            
            elif op == 'sub':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0x20 << 25) | (rs2 << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x33

            elif op == 'beq':
                # beq rs1, rs2, label
                rs1 = parse_reg(parts[1])
                rs2 = parse_reg(parts[2])
                label = parts[3]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm12 = (offset >> 12) & 1
                    imm10_5 = (offset >> 5) & 0x3F
                    imm4_1 = (offset >> 1) & 0xF
                    imm11 = (offset >> 11) & 1
                    mach_code = (imm12 << 31) | (imm10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (0 << 12) | (imm4_1 << 8) | (imm11 << 7) | 0x63
                else:
                    print(f"Error: Label '{label}' not found for beq at PC={pc}")

            elif op == 'bne':
                # bne rs1, rs2, label
                rs1 = parse_reg(parts[1])
                rs2 = parse_reg(parts[2])
                label = parts[3]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm12 = (offset >> 12) & 1
                    imm10_5 = (offset >> 5) & 0x3F
                    imm4_1 = (offset >> 1) & 0xF
                    imm11 = (offset >> 11) & 1
                    mach_code = (imm12 << 31) | (imm10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (1 << 12) | (imm4_1 << 8) | (imm11 << 7) | 0x63
                else:
                    print(f"Error: Label '{label}' not found for bne at PC={pc}")

            elif op == 'blt':
                rs1 = parse_reg(parts[1])
                rs2 = parse_reg(parts[2])
                label = parts[3]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm12 = (offset >> 12) & 1
                    imm10_5 = (offset >> 5) & 0x3F
                    imm4_1 = (offset >> 1) & 0xF
                    imm11 = (offset >> 11) & 1
                    mach_code = (imm12 << 31) | (imm10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (4 << 12) | (imm4_1 << 8) | (imm11 << 7) | 0x63

            elif op == 'bge':
                rs1 = parse_reg(parts[1])
                rs2 = parse_reg(parts[2])
                label = parts[3]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm12 = (offset >> 12) & 1
                    imm10_5 = (offset >> 5) & 0x3F
                    imm4_1 = (offset >> 1) & 0xF
                    imm11 = (offset >> 11) & 1
                    mach_code = (imm12 << 31) | (imm10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (5 << 12) | (imm4_1 << 8) | (imm11 << 7) | 0x63

            elif op == 'bltu':
                rs1 = parse_reg(parts[1])
                rs2 = parse_reg(parts[2])
                label = parts[3]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm12 = (offset >> 12) & 1
                    imm10_5 = (offset >> 5) & 0x3F
                    imm4_1 = (offset >> 1) & 0xF
                    imm11 = (offset >> 11) & 1
                    mach_code = (imm12 << 31) | (imm10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (6 << 12) | (imm4_1 << 8) | (imm11 << 7) | 0x63

            elif op == 'bgeu':
                rs1 = parse_reg(parts[1])
                rs2 = parse_reg(parts[2])
                label = parts[3]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm12 = (offset >> 12) & 1
                    imm10_5 = (offset >> 5) & 0x3F
                    imm4_1 = (offset >> 1) & 0xF
                    imm11 = (offset >> 11) & 1
                    mach_code = (imm12 << 31) | (imm10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (7 << 12) | (imm4_1 << 8) | (imm11 << 7) | 0x63

            elif op == 'jal':
                rd = parse_reg(parts[1])
                label = parts[2]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm20 = (offset >> 20) & 1
                    imm10_1 = (offset >> 1) & 0x3FF
                    imm11 = (offset >> 11) & 1
                    imm19_12 = (offset >> 12) & 0xFF
                    mach_code = (imm20 << 31) | (imm10_1 << 21) | (imm11 << 20) | (imm19_12 << 12) | (rd << 7) | 0x6F
                
            elif op == 'xor':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0 << 25) | (rs2 << 20) | (rs1 << 15) | (4 << 12) | (rd << 7) | 0x33

            elif op == 'andi':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                imm = parse_imm(parts[3], labels)
                mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (7 << 12) | (rd << 7) | 0x13

            elif op == 'ori':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                imm = parse_imm(parts[3], labels)
                mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (6 << 12) | (rd << 7) | 0x13

            elif op == 'or':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0 << 25) | (rs2 << 20) | (rs1 << 15) | (6 << 12) | (rd << 7) | 0x33
            
            elif op == 'lui':
                rd = parse_reg(parts[1])
                imm_val = parse_imm(parts[2], labels)
                mach_code = (to_hex(imm_val, 20) << 12) | (rd << 7) | 0x37

            elif op == 'jalr':
                rd = parse_reg(parts[1])
                # Support both: jalr rd, imm(rs1) and jalr rd, rs1, imm
                if len(parts) == 3:
                    # Format: jalr rd, offset(rs1)
                    match = re.match(r'(.+)\((.+)\)', parts[2])
                    if match:
                        imm = parse_imm(match.group(1), labels)
                        rs1 = parse_reg(match.group(2))
                    else:
                        # jalr rd, rs1 (implicit imm=0)
                        rs1 = parse_reg(parts[2])
                        imm = 0
                else:
                    # Format: jalr rd, rs1, imm
                    rs1 = parse_reg(parts[2])
                    imm = parse_imm(parts[3], labels)
                mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x67

            elif op == 'auipc':
                rd = parse_reg(parts[1])
                imm_val = parse_imm(parts[2], labels)
                mach_code = (to_hex(imm_val, 20) << 12) | (rd << 7) | 0x17
            
            elif op == 'fence':
                # Simplified FENCE (pred=succ=PIPO)
                mach_code = 0x0FF0000F
            
            elif op == 'ecall':
                mach_code = 0x00000073

            elif op == 'ebreak':
                mach_code = 0x00100073

            elif op == 'csrrw':
                rd = parse_reg(parts[1])
                csr = parse_imm(parts[2], labels)
                rs1 = parse_reg(parts[3])
                mach_code = (csr << 20) | (rs1 << 15) | (1 << 12) | (rd << 7) | 0x73

            elif op == 'csrrs':
                rd = parse_reg(parts[1])
                csr = parse_imm(parts[2], labels)
                rs1 = parse_reg(parts[3])
                mach_code = (csr << 20) | (rs1 << 15) | (2 << 12) | (rd << 7) | 0x73
            
            # --- LOGIC & SHIFTS (R-Type) ---
            elif op == 'and':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0 << 25) | (rs2 << 20) | (rs1 << 15) | (7 << 12) | (rd << 7) | 0x33

            elif op == 'sll':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0 << 25) | (rs2 << 20) | (rs1 << 15) | (1 << 12) | (rd << 7) | 0x33

            elif op == 'srl':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0 << 25) | (rs2 << 20) | (rs1 << 15) | (5 << 12) | (rd << 7) | 0x33

            elif op == 'sra':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0x20 << 25) | (rs2 << 20) | (rs1 << 15) | (5 << 12) | (rd << 7) | 0x33
            
            # --- COMPARE (R-Type) ---
            elif op == 'slt':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0 << 25) | (rs2 << 20) | (rs1 << 15) | (2 << 12) | (rd << 7) | 0x33

            elif op == 'sltu':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                rs2 = parse_reg(parts[3])
                mach_code = (0 << 25) | (rs2 << 20) | (rs1 << 15) | (3 << 12) | (rd << 7) | 0x33

            # --- LOGIC & SHIFTS (I-Type) ---
            elif op == 'xori':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                imm = parse_imm(parts[3], labels)
                mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (4 << 12) | (rd << 7) | 0x13
            
            elif op == 'slti':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                imm = parse_imm(parts[3], labels)
                mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (2 << 12) | (rd << 7) | 0x13

            elif op == 'sltiu':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                imm = parse_imm(parts[3], labels)
                mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (3 << 12) | (rd << 7) | 0x13
            
            elif op == 'srai':
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                shamt = parse_imm(parts[3], labels)
                mach_code = (0x20 << 25) | (shamt << 20) | (rs1 << 15) | (5 << 12) | (rd << 7) | 0x13

            # --- LOADS (I-Type) ---
            elif op in ['lb', 'lh', 'lbu', 'lhu']:
                rd = parse_reg(parts[1])
                match = re.match(r'(.+)\((.+)\)', parts[2])
                if match:
                    imm = parse_imm(match.group(1), labels)
                    rs1 = parse_reg(match.group(2))
                    # funct3 mapping
                    f3 = 0
                    if op == 'lh': f3 = 1
                    if op == 'lbu': f3 = 4
                    if op == 'lhu': f3 = 5
                    if op == 'lb': f3 = 0
                    mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | 0x03

            # --- STORES (S-Type) ---
            elif op in ['sb', 'sh']:
                rs2 = parse_reg(parts[1])
                match = re.match(r'(.+)\((.+)\)', parts[2])
                if match:
                    imm = parse_imm(match.group(1), labels)
                    rs1 = parse_reg(match.group(2))
                    f3 = 0
                    if op == 'sh': f3 = 1
                    if op == 'sb': f3 = 0
                    imm11_5 = (imm >> 5) & 0x7F
                    imm4_0 = imm & 0x1F
                    mach_code = (imm11_5 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (imm4_0 << 7) | 0x23

            
            elif op == '.word':
                val = parse_imm(parts[1], labels)
                mach_code = val & 0xFFFFFFFF
            
            else:
                # Unrecognized instruction!
                print(f"ERROR: Unrecognized instruction '{op}' at PC={pc}: {line}")
                print(f"       This instruction is not supported by the assembler.")
                raise ValueError(f"Unsupported instruction: {op}")

        except Exception as e:
            print(f"Error assembling line at PC={pc}: {line}")
            print(f"  Exception: {e}")
            raise  # Re-raise to stop assembly
            
        hex_output.append(f"{mach_code:08x}")

    with open(output_file, 'w') as f:
        for h in hex_output:
            f.write(h + '\n')
    print(f"Assembled {len(hex_output)} instructions to {output_file}")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("Usage: python3 simple_assembler.py input.s output.hex")
    else:
        assemble(sys.argv[1], sys.argv[2])
