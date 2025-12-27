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
        if base_dir is None:
            base_dir = os.path.dirname(os.path.abspath(filename))
        
        result_lines = []
        try:
            with open(filename, 'r') as f:
                for line in f:
                    # Check for .include directive
                    stripped = line.strip()
                    if stripped.startswith('.include'):
                        # Extract filename: .include "path/to/file.s"
                        import re
                        match = re.match(r'\.include\s+"([^"]+)"', stripped)
                        if match:
                            include_path = match.group(1)
                            # Resolve relative to base_dir
                            full_path = os.path.join(base_dir, include_path)
                            # Recursively include
                            result_lines.extend(read_file_with_includes(full_path, base_dir))
                        else:
                            print(f"Warning: Invalid .include syntax: {stripped}")
                    else:
                        result_lines.append(line)
        except FileNotFoundError:
            print(f"Error: Could not find included file: {filename}")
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
        for line in lines:
            # Preserve original line if it's a comment or empty
            comment_split = line.split('#', 1)
            clean_part = comment_split[0].split('//', 1)[0]
            stripped = clean_part.strip()
            
            if not stripped or stripped.startswith('.'):
                result.append(line)
                continue
            
            # Handle labels: "label: instr"
            prefix = ""
            if ':' in clean_part:
                idx = line.find(':')
                prefix = line[:idx+1] # Keep label including original whitespace/colon
                instr = line[idx+1:].strip()
                if not instr:
                    result.append(prefix)
                    continue
                line = instr
                stripped = instr
            
            parts = stripped.replace(',', ' ').split()
            if not parts:
                if prefix: result.append(prefix)
                continue
                
            op = parts[0].lower()
            
            math_map = {'mul': '__mul', 'div': '__div', 'mod': '__mod', 'pow': '__power'}
            math_imm_map = {'muli': '__mul', 'divi': '__div', 'modi': '__mod', 'powi': '__power'}
            
            def is_reg(s):
                s = s.lower().strip()
                return s.startswith('x') or s in ['zero', 'ra', 'sp', 'gp', 'tp', 't0', 't1', 't2', 's0', 'fp', 's1', 'a0', 'a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'a7', 's2', 's3', 's4', 's5', 's6', 's7', 's8', 's9', 's10', 's11', 't3', 't4', 't5', 't6']

            if op in math_map and len(parts) >= 4:
                if prefix: result.append(prefix)
                rd, rs1, rs2 = parts[1], parts[2], parts[3]
                # Intelligently use mv for registers and li for literals
                result.append(f"    {'mv' if is_reg(rs1) else 'li'} a0, {rs1}")
                result.append(f"    {'mv' if is_reg(rs2) else 'li'} a1, {rs2}")
                result.append(f"    jal ra, {math_map[op]}")
                result.append(f"    mv {rd}, a0")
            elif op in math_imm_map and len(parts) >= 4:
                if prefix: result.append(prefix)
                rd, rs1, imm = parts[1], parts[2], parts[3]
                result.append(f"    {'mv' if is_reg(rs1) else 'li'} a0, {rs1}")
                result.append(f"    li a1, {imm}")
                result.append(f"    jal ra, {math_imm_map[op]}")
                result.append(f"    mv {rd}, a0")
            elif op == 'nop':
                if prefix: result.append(prefix)
                result.append("    addi x0, x0, 0")
            else:
                if prefix:
                    result.append(prefix + " " + line)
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
        # Format: .eqv NAME VALUE
        if line.startswith('.eqv'):
            parts = line.split()
            if len(parts) >= 3:
                name = parts[1].replace(',', '')
                val = " ".join(parts[2:]) # Take rest of line as value
                constants[name] = val
            continue

        # Substitute constants (naive string replace)
        for name, val in constants.items():
            # word boundary check would be better, but simple replace suffices for now
            if name in line:
                 line = line.replace(name, val)

        if line.startswith('.'): continue # Ignore other directives
        
        if ':' in line:
            label, rest = line.split(':')
            labels[label.strip()] = pc
            line = rest.strip()
        
        if line:
            clean_lines.append((pc, line))
            pc += 4  # 4 bytes per instruction

    # Pass 2: Assemble
    hex_output = []
    
    for pc, line in clean_lines:
        parts = line.replace(',', ' ').split()
        if not parts: continue
        op = parts[0]
        mach_code = 0
        
        try:
            # Define expected operand counts for better error messages
            operand_counts = {
                'add': 3, 'sub': 3, 'and': 3, 'or': 3, 'xor': 3,
                'sll': 3, 'srl': 3, 'sra': 3, 'slt': 3, 'sltu': 3,
                'addi': 3, 'slti': 3, 'sltiu': 3, 'xori': 3, 'ori': 3, 'andi': 3,
                'slli': 3, 'srli': 3, 'srai': 3,
                'lw': 2, 'lh': 2, 'lb': 2, 'lhu': 2, 'lbu': 2,
                'sw': 2, 'sh': 2, 'sb': 2,
                'beq': 3, 'bne': 3, 'blt': 3, 'bge': 3, 'bltu': 3, 'bgeu': 3, 'bnez': 2,
                'jal': 2, 'jalr': 2,  # Can be 2 or 3
                'lui': 2, 'auipc': 2,
            }
            
            # Check operand count if we know what to expect
            if op in operand_counts:
                expected = operand_counts[op]
                actual = len(parts) - 1  # Subtract opcode
                if actual < expected:
                    print(f"ERROR: Missing operands for '{op}' at PC={pc}")
                    print(f"       Expected {expected} operands, found {actual}")
                    print(f"       Line: {line}")
                    raise ValueError(f"Incomplete instruction: {op}")
            
            if op == 'li': 
                # li rd, imm - Load immediate (pseudo)
                # Smart expansion based on immediate value:
                #   Small imm (-2048 to 2047): addi rd, x0, imm
                #   Large imm: lui + addi
                rd = parse_reg(parts[1])
                imm = parse_imm(parts[2], labels)
                
                # Sign extend to 32-bit
                if imm & 0x80000000:
                    imm = imm | 0xFFFFFFFF00000000  # Sign extend for Python
                imm = imm & 0xFFFFFFFF  # Keep 32-bit
                
                # Check if fits in 12-bit signed immediate
                if -2048 <= imm <= 2047 or (imm >= 0xFFFFF800 and imm <= 0xFFFFFFFF):
                    # Use single addi
                    mach_code = (to_hex(imm, 12) << 20) | (0 << 15) | (0 << 12) | (rd << 7) | 0x13
                    hex_output.append(f"{mach_code:08x}")
                    continue  # Skip the normal append at end
                else:
                    # Need lui + addi
                    # Upper 20 bits
                    upper = (imm >> 12) & 0xFFFFF
                    # Lower 12 bits
                    lower = imm & 0xFFF
                    
                    # Adjust for sign extension (if lower[11] is set, increment upper)
                    if lower & 0x800:
                        upper = (upper + 1) & 0xFFFFF
                    
                    # lui rd, upper
                    lui_code = (upper << 12) | (rd << 7) | 0x37
                    hex_output.append(f"{lui_code:08x}")
                    
                    # addi rd, rd, lower
                    addi_code = (to_hex(lower, 12) << 20) | (rd << 15) | (0 << 12) | (rd << 7) | 0x13
                    hex_output.append(f"{addi_code:08x}")
                    continue  # Skip the normal append at end
                
            if op == 'mv':
                # mv rd, rs - Copy register (pseudo)
                # Expands to: addi rd, rs, 0
                rd = parse_reg(parts[1])
                rs = parse_reg(parts[2])
                mach_code = (0 << 20) | (rs << 15) | (0 << 12) | (rd << 7) | 0x13
            
            elif op == 'not':
                # not rd, rs - Bitwise NOT (pseudo)
                # Expands to: xori rd, rs, -1
                rd = parse_reg(parts[1])
                rs = parse_reg(parts[2])
                mach_code = (0xFFF << 20) | (rs << 15) | (4 << 12) | (rd << 7) | 0x13
            
            elif op == 'neg':
                # neg rd, rs - Two's complement negation (pseudo)
                # Expands to: sub rd, x0, rs
                rd = parse_reg(parts[1])
                rs = parse_reg(parts[2])
                mach_code = (0x20 << 25) | (rs << 20) | (0 << 15) | (0 << 12) | (rd << 7) | 0x33
            
            elif op == 'seqz':
                # seqz rd, rs - Set if equal to zero (pseudo)
                # Expands to: sltiu rd, rs, 1
                rd = parse_reg(parts[1])
                rs = parse_reg(parts[2])
                mach_code = (1 << 20) | (rs << 15) | (3 << 12) | (rd << 7) | 0x13
            
            elif op == 'snez':
                # snez rd, rs - Set if not equal to zero (pseudo)
                # Expands to: sltu rd, x0, rs
                rd = parse_reg(parts[1])
                rs = parse_reg(parts[2])
                mach_code = (0 << 25) | (rs << 20) | (0 << 15) | (3 << 12) | (rd << 7) | 0x33
                
            elif op == 'addi': 
                # addi rd, rs1, imm
                rd = parse_reg(parts[1])
                rs1 = parse_reg(parts[2])
                imm = parse_imm(parts[3], labels)
                mach_code = (to_hex(imm, 12) << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x13
                
            elif op == 'add':
                # add rd, rs1, rs2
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

            elif op == 'bnez':
                # bnez rs1, label -> bne rs1, x0, label
                rs1 = parse_reg(parts[1])
                label = parts[2]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm12 = (offset >> 12) & 1
                    imm10_5 = (offset >> 5) & 0x3F
                    imm4_1 = (offset >> 1) & 0xF
                    imm11 = (offset >> 11) & 1
                    mach_code = (imm12 << 31) | (imm10_5 << 25) | (0 << 20) | (rs1 << 15) | (1 << 12) | (imm4_1 << 8) | (imm11 << 7) | 0x63
                else:
                    print(f"Warning: Label {label} not found")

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

            elif op == 'bgt':
                # bgt rs1, rs2, label -> blt rs2, rs1, label
                rs1 = parse_reg(parts[2]) # swap
                rs2 = parse_reg(parts[1]) # swap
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
            
            elif op == 'ble':
                # ble rs1, rs2, label -> bge rs2, rs1, label
                rs1 = parse_reg(parts[2]) # swap
                rs2 = parse_reg(parts[1]) # swap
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
            
            elif op == 'bgtu':
                # bgtu rs1, rs2, label -> bltu rs2, rs1, label
                rs1 = parse_reg(parts[2]) # swap
                rs2 = parse_reg(parts[1]) # swap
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

            elif op == 'bleu':
                # bleu rs1, rs2, label -> bgeu rs2, rs1, label
                rs1 = parse_reg(parts[2]) # swap
                rs2 = parse_reg(parts[1]) # swap
                label = parts[3]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm12 = (offset >> 12) & 1
                    imm10_5 = (offset >> 5) & 0x3F
                    imm4_1 = (offset >> 1) & 0xF
                    imm11 = (offset >> 11) & 1
                    mach_code = (imm12 << 31) | (imm10_5 << 25) | (rs2 << 20) | (rs1 << 15) | (7 << 12) | (imm4_1 << 8) | (imm11 << 7) | 0x63

            elif op == 'j':
                label = parts[1]
                if label in labels:
                    target = labels[label]
                    offset = target - pc
                    imm20 = (offset >> 20) & 1
                    imm10_1 = (offset >> 1) & 0x3FF
                    imm11 = (offset >> 11) & 1
                    imm19_12 = (offset >> 12) & 0xFF
                    mach_code = (imm20 << 31) | (imm10_1 << 21) | (imm11 << 20) | (imm19_12 << 12) | (0 << 7) | 0x6F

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
                
            elif op == 'ret':
                mach_code = 0x00008067
                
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
