"""Exercise the patched resource selection logic without a Windows compiler."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parent
p=argparse.ArgumentParser(description=__doc__)
p.add_argument("cmake",type=Path)
p.add_argument("pinned_cmakelists",type=Path)
p.add_argument("good_public_pack",type=Path)
a=p.parse_args()

with tempfile.TemporaryDirectory() as folder:
    work=Path(folder)
    (work/"cmake").mkdir()
    shutil.copyfile(ROOT/"cmake"/"DtdPublicResourceGuard.cmake",work/"cmake"/"DtdPublicResourceGuard.cmake")
    shutil.copyfile(a.pinned_cmakelists,work/"CMakeLists.txt")
    subprocess.run(["git","apply",str(ROOT/"dtd-public-resource-selection.patch")],cwd=work,check=True)
    full=(work/"CMakeLists.txt").read_text()
    host=full[full.index("option(DTD_PUBLIC_VALIDATION"):full.index("set_target_properties(MikuDanceStudio",full.index("option(DTD_PUBLIC_VALIDATION"))]
    mme=full[full.index("# Resource IDs are distinct"):full.index("include(CTest)")]
    env="""
set(WIN32 TRUE)
set(CMAKE_SIZEOF_VOID_P 8)
function(add_custom_target)
endfunction()
function(target_include_directories)
endfunction()
function(add_executable)
endfunction()
function(add_dependencies)
endfunction()
function(target_link_libraries)
endfunction()
function(target_link_options)
endfunction()
function(find_package)
  set(Python3_EXECUTABLE python PARENT_SCOPE)
endfunction()
function(add_custom_command)
endfunction()
function(target_sources)
endfunction()
"""
    checks="""
if(DTD_PUBLIC_VALIDATION)
  if(NOT MIKUDANCESTUDIO_HOST_RES MATCHES "public-resources\\.rc$" OR MIKUDANCESTUDIO_HOST_RES_LINK
      OR DTD_MME_DIALOG_SOURCE OR NOT DTD_MME_ICON_SOURCE MATCHES "public-fx\\.ico$")
    message(FATAL_ERROR "Public target can reach original sources")
  endif()
else()
  if(NOT MIKUDANCESTUDIO_HOST_RES_LINK MATCHES "gen_resources_x64\\.res$"
      OR NOT DTD_MME_DIALOG_SOURCE MATCHES "MMEffect\\.rc$" OR NOT DTD_MME_ICON_SOURCE MATCHES "res_mme\\.ico$")
    message(FATAL_ERROR "Private original target changed")
  endif()
endif()
"""
    script=work/"exercise.cmake"
    script.write_text(env+host+mme+checks)
    def run(*args):
        return subprocess.run([str(a.cmake.resolve()),*args,"-P",str(script)],cwd=work,
                              text=True,capture_output=True)
    for switches in ((),("-DDTD_PUBLIC_VALIDATION=ON",f"-DDTD_PUBLIC_RESOURCE_DIR={a.good_public_pack.resolve()}")):
        r=run(*switches)
        if r.returncode: raise SystemExit(r.stderr)
    r=run("-DDTD_PUBLIC_VALIDATION=ON")
    if r.returncode==0 or "requires an absolute authored resource directory" not in r.stderr:
        raise SystemExit(r.stderr or "missing public pack was accepted")
    print("PASS: patched public/private CMake branches; missing public pack cannot fall back")
