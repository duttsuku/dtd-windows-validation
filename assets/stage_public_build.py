"""Assemble the public candidate's full build inputs from the authored resource tools."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

from generate_public_menus import generate
from stage_public_render import make
from write_combined_public_rc import write

ROOT=Path(__file__).resolve().parent
MANIFEST="""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity name="DTD.Validation" version="1.0.0.0" type="win32" processorArchitecture="amd64"/>
  <description>DTD Windows validation</description>
  <dependency><dependentAssembly>
    <assemblyIdentity type="win32" name="Microsoft.Windows.Common-Controls" version="6.0.0.0"
                      processorArchitecture="amd64" publicKeyToken="6595b64144ccf1df" language="*"/>
  </dependentAssembly></dependency>
  <file name="Data\\MMDxShow.dll">
    <comClass clsid="{2F1713B8-DD1F-4186-93BE-FDA50BF687C7}" threadingModel="Apartment"/>
  </file>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security><requestedPrivileges>
      <requestedExecutionLevel level="asInvoker" uiAccess="false"/>
    </requestedPrivileges></security>
  </trustInfo>
</assembly>
"""

def stage(root):
    root.mkdir(exist_ok=False)
    make(root/"render")
    subprocess.run([sys.executable,str(ROOT/"generate_public_ui.py"),str(root/"ui")],check=True)
    write(root)
    (root/"public-menu.rc").write_text(generate(),encoding="utf-8")
    shutil.copyfile(ROOT/"public_effect_controls.rc",root/"public_effect_controls.rc")
    # The existing MME icon generator will assign its own ID range from this owned art.
    # Both resource groups intentionally use the DTD mark for the QA release.
    shutil.copyfile(root/"ui"/"app.ico",root/"public-fx.ico")
    (root/"dtd-public.manifest").write_text(MANIFEST,encoding="utf-8")
    resource=root/"public-resources.rc"
    with resource.open("a",encoding="utf-8") as f:
        f.write('#include "public-menu.rc"\n#include "public_effect_controls.rc"\n')
        f.write('LANGUAGE 0x09, 0x01\n1 24 "dtd-public.manifest"\n')
        f.write('52390 RCDATA { 0x4454, 0x4450, 1 }\n')
    files={f.relative_to(root).as_posix():hashlib.sha256(f.read_bytes()).hexdigest()
           for f in sorted(root.rglob("*")) if f.is_file()}
    (root/"dtd-public-build.json").write_text(
        json.dumps({"format":1,"flavor":"dtd-public-validation","files":files},indent=2)+"\n",encoding="utf-8")

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("new_output",type=Path)
    stage(p.parse_args().new_output)
