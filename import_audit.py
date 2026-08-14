#!/usr/bin/env python3
"""Audit imports - improved: handles multi-line imports, detects type usage."""
import os
import re
from collections import defaultdict

SRC_DIR = "/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets"

def find_ets_files(root):
    files = []
    for dirpath, dirnames, filenames in os.walk(root):
        for f in filenames:
            if f.endswith('.ets'):
                files.append(os.path.relpath(os.path.join(dirpath, f), root))
    return sorted(files)

def parse_imports_v2(filepath):
    """Parse all imports and return (name, module, position_in_file). Returns list of (name, module, end_pos)."""
    results = []
    fullpath = os.path.join(SRC_DIR, filepath)
    with open(fullpath, 'r') as f:
        content = f.read()
    
    # Pattern for: import { A, B as C } from 'module'
    # Handle multi-line by joining lines
    joined = content
    
    # Single-line import { ... } from '...'
    for m in re.finditer(r"import\s+\{([^}]*)\}\s+from\s+'([^']+)'", joined):
        names_str = m.group(1)
        module = m.group(2)
        end_pos = m.end()
        # Split names, handle 'as' aliases
        for part in names_str.split(','):
            part = part.strip()
            if not part:
                continue
            # Handle 'name as alias'
            if ' as ' in part:
                name = part.split(' as ')[0].strip()
            else:
                name = part
            results.append((name, module, end_pos))
    
    # Pattern for: import Name from 'module'
    for m in re.finditer(r"import\s+(\w+)\s+from\s+'([^']+)'", joined):
        name = m.group(1)
        module = m.group(2)
        end_pos = m.end()
        results.append((name, module, end_pos))
    
    return results, content

def is_module_import(path):
    return not (path.startswith('@kit.') or path.startswith('@ohos.'))

def resolve_import_path(import_path, current_file):
    current_dir = os.path.dirname(current_file)
    if import_path.startswith('.'):
        resolved = os.path.normpath(os.path.join(current_dir, import_path))
        if not resolved.endswith('.ets'):
            resolved += '.ets'
        return resolved
    return import_path

def main():
    files = find_ets_files(SRC_DIR)
    print(f"=== Found {len(files)} .ets source files ===\n")
    
    # Phase 1: Unused imports
    print("=" * 60)
    print("PHASE 1: UNUSED IMPORTS (project modules only)")
    print("=" * 60)
    
    issues = []
    
    for filepath in files:
        imports, content = parse_imports_v2(filepath)
        
        for name, module, end_pos in imports:
            if not is_module_import(module):
                continue
            
            after = content[end_pos:]
            
            # Look for the name as a standalone word in the rest of the file
            # But skip comments and string literals (roughly)
            # Remove string content
            cleaned = re.sub(r"'[^']*'", "", after)
            cleaned = re.sub(r'"[^"]*"', "", cleaned)
            cleaned = re.sub(r'`[^`]*`', "", cleaned)
            # Remove single-line comments
            cleaned = re.sub(r'//[^\n]*', '', cleaned)
            # Remove block comments
            cleaned = re.sub(r'/\*.*?\*/', '', cleaned, flags=re.DOTALL)
            
            usage_count = len(re.findall(r'\b' + re.escape(name) + r'\b', cleaned))
            
            if usage_count == 0:
                issues.append((filepath, name, module))
    
    if not issues:
        print("  No unused imports found!")
    else:
        # Group by file
        by_file = defaultdict(list)
        for fp, name, mod in issues:
            by_file[fp].append((name, mod))
        
        for fp in sorted(by_file.keys()):
            entries = by_file[fp]
            print(f"\n  📁 {fp}")
            for name, mod in entries:
                print(f"     ✗ {name} (from '{mod}')")
    
    print(f"\n  Total unused import items: {len(issues)}")
    
    # Phase 2: Circular dependencies
    print("\n" + "=" * 60)
    print("PHASE 2: CIRCULAR DEPENDENCIES")
    print("=" * 60)
    
    graph = defaultdict(set)
    
    for filepath in files:
        imports, _ = parse_imports_v2(filepath)
        seen_modules = set()
        for name, module, _ in imports:
            if not is_module_import(module):
                continue
            resolved = resolve_import_path(module, filepath)
            if resolved in files and resolved != filepath:
                graph[filepath].add(resolved)
    
    WHITE, GRAY, BLACK = 0, 1, 2
    color = {f: WHITE for f in files}
    cycles = []
    
    def dfs(u, path, visited_edges):
        color[u] = GRAY
        path.append(u)
        for v in sorted(graph.get(u, set())):
            edge = (u, v)
            if edge in visited_edges:
                continue
            visited_edges.add(edge)
            if color[v] == GRAY:
                cycle_start = path.index(v)
                cycle = path[cycle_start:] + [v]
                cycles.append(cycle)
            elif color[v] == WHITE:
                dfs(v, path, visited_edges)
        path.pop()
        color[u] = BLACK
    
    dfs_visited = set()
    for f in sorted(files):
        if color[f] == WHITE:
            dfs(f, [], dfs_visited)
    
    if not cycles:
        print("  No circular dependencies found!")
    else:
        seen_cycles = set()
        for i, cycle in enumerate(cycles):
            # Normalize
            norm = tuple(sorted(cycle[:-1]))
            if norm in seen_cycles:
                continue
            seen_cycles.add(norm)
            
            print(f"\n  🔄 Cycle {len(seen_cycles)}:")
            for j, node in enumerate(cycle):
                arrow = "  →  " if j < len(cycle) - 1 else "  ↩"
                print(f"     {node}{arrow}")
        
        print(f"\n  Total unique circular dependency chains: {len(seen_cycles)}")
    
    total = len(issues) + len(seen_cycles)
    print(f"\n{'='*60}")
    print(f"SUMMARY: {len(issues)} unused imports ({'✅ clean' if len(issues)==0 else '⚠️ needs cleanup'}) + "
          f"{len(seen_cycles)} circular deps ({'✅ clean' if len(seen_cycles)==0 else '⚠️ needs cleanup'})")
    print(f"Total issues: {total}")

if __name__ == '__main__':
    main()
