#!/usr/bin/env python3
"""Read only enumerated status receipts; no paths, pixels or app strings output."""
import json,sys
labels=(
    "outer_reached","normal_present_not_taken","normal_present_reached",
    "frame_not_paused_zero","swapchain_or_window","scene_pre","backbuffer",
    "backbuffer_msaa","backbuffer_format","viewport_crop","system_surface",
    "readback","lock_or_unlock","present_hr","scene_post","commit","complete",
    "resolve_create","resolve_stretch","resolve_accepted",
)
def decode(data):
    if not 0<len(data)<=len(labels) or len(data)!=len(set(data)) or not all(1<=v<=len(labels) for v in data):
        raise ValueError("invalid_status_receipt")
    return {"diagnostic":"baseline_complete" if data[-1]==17 else "baseline_incomplete",
            "gates":[labels[v-1] for v in data]}
if __name__=="__main__":
    try:
        with open(sys.argv[1],"rb") as f: data=f.read(len(labels)+1)
        print(json.dumps(decode(data)))
    except (OSError,ValueError,IndexError):
        print(json.dumps({"diagnostic":"baseline_status_unavailable"}))
        sys.exit(2)
