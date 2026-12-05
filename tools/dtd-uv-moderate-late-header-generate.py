#!/usr/bin/env python3
"""Emit only the held native tape header after exact historic late overlay; no launch."""
import hashlib, pathlib, re, sys
def pinned(path,want):
    b=pathlib.Path(path).read_bytes()
    actual=hashlib.sha1(f"blob {len(b)}\0".encode()+b).hexdigest()
    if actual!=want:raise SystemExit("Exact current late donor changed")
    return b.decode()
base=pinned(sys.argv[1],"607f6fd042e8a3eb00ec386b1e1a94c24d22af68").splitlines(True)
guard=pinned(sys.argv[2],"ca49c61a9398f023be167e1b50436eed6a4c5985").splitlines(True)
if guard[:2]!=["--- a/include/mikudancestudio/PmxUvTape.hpp\n","+++ b/include/mikudancestudio/PmxUvTape.hpp\n"]:
    raise SystemExit("Unexpected native late header patch path")
end=guard.index("--- a/src/model/pmx_load.cpp\n")
out=[]; i=0
for line in guard[2:end]:
    if line.startswith("@@"):
        start=int(re.match(r"@@ -(\d+)(?:,\d+)? \+",line).group(1))-1
        if start<i:raise SystemExit("Overlapping header patch")
        out+=base[i:start];i=start
    elif line[0] in " -":
        if base[i]!=line[1:]:raise SystemExit("Native late header patch context mismatch")
        if line[0]==" ":out.append(base[i])
        i+=1
    elif line.startswith("+"):out.append(line[1:])
    else:raise SystemExit("Unexpected header hunk line")
s="".join(out+base[i:])
def rep(x,y):
    global s
    if s.count(x)!=1:raise SystemExit("Moderate header anchor mismatch")
    s=s.replace(x,y,1)
rep("    unsigned lateCase_{}; // zero selects the untouched legacy fixture lane",
    "    unsigned lateCase_{}; // zero stock/eager; 1–3 original late; 4–5 held moderate visual")
rep("    bool armed_{}, done_{};",r'''    static unsigned moderate_visual_case(const wchar_t* path,DWORD bytes) noexcept {
        if (bytes!=212239u) return 0;
        const auto* leaf=std::wcsrchr(path,L'\\');
        if (!leaf || leaf-path<6 || std::wcsncmp(leaf-6,L"\\model",6)!=0) return 0;
        ++leaf;
        if (std::wcscmp(leaf,L"UvModerateEarly.pmx")==0) return 4;
        if (std::wcscmp(leaf,L"UvModerateLate.pmx")==0) return 5;
        return 0;
    }
    bool armed_{}, done_{};''')
rep('        if (lateSetting!=0) {',r'''        wchar_t moderate[2]{};
        SetLastError(ERROR_SUCCESS);
        const auto visualSetting=GetEnvironmentVariableW(L"DTD_PMX_UV_TAPE_MODERATE_VISUAL",moderate,2);
        const auto visualError=visualSetting?ERROR_SUCCESS:GetLastError();
        if (visualSetting!=0 || visualError!=ERROR_ENVVAR_NOT_FOUND) {
            // Explicit held lane: a mismatch fails here, never falls through to old specimens.
            if (visualSetting!=1 || moderate[0]!=L'1' || lateSetting!=1 || late[0]!=L'1' ||
                !(lateCase_=moderate_visual_case(owned,owned_.nFileSizeLow))) return;
        } else if (lateSetting!=0) {''')
rep("        if (lateCase_ != 0) {",r'''        if (lateCase_ >= 4) {
            if (model.vertexCount!=2048 || model.morphCount!=4 || !model.pmxVertices || !model.morphs ||
                h.counts[0]!=304 || h.counts[1]!=304 || (mask_!=0 && mask_!=3) ||
                model.morphs[0].type!=4 || model.morphs[1].type!=4 ||
                model.morphs[2].type!=5 || model.morphs[3].type!=5 ||
                std::strcmp(model.morphs[0].name,"PriorUv1")!=0 ||
                std::strcmp(model.morphs[1].name,"UVCase2")!=0 ||
                std::strcmp(model.morphs[2].name,"PriorUv2")!=0 ||
                std::strcmp(model.morphs[3].name,"UVCase1")!=0) return;
            h.magic[7]='3'; // same owned local wire layout, separate moderate-visual scope
        } else if (lateCase_ != 0) {''')
sys.stdout.write(s)
