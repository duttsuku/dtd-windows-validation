#!/usr/bin/env python3
"""Generate original DTD-owned DX9/MME UV signature scene; default no writes."""
import argparse, hashlib, pathlib, struct
def pack(f,*x):return struct.pack("<"+f,*x)
def txt(s):
    b=s.encode("utf-16le")
    return pack("i",len(b))+b
def pmx():
    b=bytearray(b"PMX "+pack("fB",2.,8)+bytes((0,2,4,4,4,4,4,4)))
    b+=txt("DTD Owned UV Color")*2+txt("Source-owned diagnostic only")*2
    b+=pack("i",8)
    for panel,(left,right,u1,u2) in enumerate(((-5,-1,(.25,.125,.375,.25),(.125,.625,.875,.25)),
                                                (1,5,(.625,.125,.375,.75),(.125,.25,.875,.25)))):
        for x,y,u,v in ((left,6,0,0),(right,6,1,0),(left,12,0,1),(right,12,1,1)):
            b+=pack("8f8fBif",x,y,0,0,0,-1,u,v,*u1,*u2,0,0,1.)
    b+=pack("i12i",12,0,3,1,0,2,3,4,7,5,4,6,7)
    b+=pack("ii",0,1)+txt("UVProbe")*2
    b+=pack("11fB",.1,.8,.25,1,0,0,0,1,.1,.1,.1,1)
    b+=pack("5fiiBBB",0,0,0,1,0,-1,-1,0,1,0)+txt("")+pack("ii",12,1)
    b+=txt("Root")*2+pack("3fiiH3f",0,0,0,-1,0,30,0,1,0)
    b+=pack("i",3)
    for name,typ,verts,offset in (("Unchanged",4,[0],(0,0,0,0)),
                                  ("UVCase1",5,[4,5,6,7],(0,.5,0,0)),
                                  ("UVCase2",4,[0,1,2,3],(.5,0,0,0))):
        b+=txt(name)*2+pack("BBi",4,typ,len(verts))
        for v in verts:b+=pack("i4f",v,*offset)
    b+=bytes(12)
    return bytes(b)
def fx():
    shader="""// DTD-owned D3D9 diagnostic: no texture, Ray, history, clock or private assets.
float4x4 ModelViewProjection : WORLDVIEWPROJECTION;
struct Vout { float4 position : POSITION; float3 code : TEXCOORD0; };
Vout ToClip(float4 position : POSITION, float4 uv1 : TEXCOORD1, float4 uv2 : TEXCOORD2) {
    Vout o;
    o.position = mul(position, ModelViewProjection);
    o.code = float3(uv1.x, uv2.y, uv1.w);
    return o;
}
float4 Encode(float3 code : TEXCOORD0) : COLOR0 {
    return float4(code,1.0);
}
"""
    tuning="""    pass P {
        CullMode = NONE;
        AlphaBlendEnable = FALSE;
        AlphaTestEnable = FALSE;
        ZEnable = TRUE;
        ZWriteEnable = TRUE;
        SRGBWriteEnable = FALSE;
        FogEnable = FALSE;
        VertexShader = compile vs_3_0 ToClip();
        PixelShader = compile ps_3_0 Encode();
    }
"""
    for name,tag in (("ProbeObject","object"),("ProbeShadowedObject","object_ss")):
        shader+=f'technique {name} < string MMDPass = "{tag}"; > {{\n'+tuning+"}\n"
    for name,tag in (("EdgeFallback","edge"),("ShadowFallback","shadow"),("ZPlotFallback","zplot")):
        shader+=f'technique {name} < string MMDPass = "{tag}"; > {{}}\n'
    return shader.encode("ascii")
def main():
    p=argparse.ArgumentParser();p.add_argument("--output",type=pathlib.Path)
    a=p.parse_args()
    data={"UvColorProbe.pmx":pmx(),"UvColorProbe.fx":fx()}
    if a.output:a.output.mkdir(exist_ok=False)
    for name,b in data.items():
        if a.output:(a.output/name).write_bytes(b)
        print(name,len(b),hashlib.sha256(b).hexdigest())
if __name__=="__main__": main()
