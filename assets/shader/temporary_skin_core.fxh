// DTD temporary public QA effect. Authored implementation, not the stock effect.
// Material and technique names are the existing renderer interface.
#ifndef DTD_VS_PROFILE
#define DTD_VS_PROFILE vs_2_0
#define DTD_PS_PROFILE ps_2_0
#endif

float4x4 matWorldViewProj;
float4x4 matLightViewProj;
float4x4 matRotate;
float4 EgColor;
float4 LightDir;
float4 ToonColor = float4(1, 1, 1, 1);
float4 MatDifColor = float4(1, 1, 1, 1);
float4 MatAmbColor;
float4 MatEmsColor;
float4 TexCAdd;
float4 TexCMul = float4(1, 1, 1, 1);
float4 SphCAdd;
float4 SphCMul = float4(1, 1, 1, 1);
bool spadd;

sampler SurfaceTex : register(s1);
sampler AuxTex : register(s2);

struct MaterialLink {
    float4 clip : POSITION;
    float3 n : TEXCOORD0;
    float2 uv : TEXCOORD1;
    float2 secondaryUV : TEXCOORD2;
};
struct DepthLink {
    float4 clip : POSITION;
    float2 ratio : TEXCOORD0;
};
float3 unit(float3 v) {
    return v * rsqrt(max(dot(v, v), 0.000001));
}
MaterialLink Geometry(float4 p, float3 n, float2 uv, float2 secondaryUV) {
    MaterialLink o;
    o.clip = mul(p, matWorldViewProj);
    o.n = n;
    o.uv = uv;
    o.secondaryUV = secondaryUV;
    return o;
}
MaterialLink NoUV(float4 p : POSITION, float3 n : NORMAL) { return Geometry(p,n,0,0); }
MaterialLink OneUV(float4 p : POSITION, float3 n : NORMAL, float2 uv : TEXCOORD0) { return Geometry(p,n,uv,0); }
MaterialLink ExtraUV(float4 p : POSITION, float3 n : NORMAL, float2 uv1 : TEXCOORD1) { return Geometry(p,n,0,uv1); }
MaterialLink BothUV(float4 p : POSITION, float3 n : NORMAL, float2 uv : TEXCOORD0, float2 uv1 : TEXCOORD1) {
    return Geometry(p,n,uv,uv1);
}
float4 OutlineVS(float4 p : POSITION) : POSITION { return mul(p, matWorldViewProj); }
float4 OutlinePS() : COLOR0 { return EgColor; }
DepthLink DepthVS(float4 p : POSITION) {
    DepthLink o;
    o.clip = mul(p, matLightViewProj);
    o.ratio = o.clip.zw;
    return o;
}
float4 DepthPS(DepthLink i) : COLOR0 {
    float d = saturate(i.ratio.x / max(0.00001, i.ratio.y));
    return float4(d, d, d, 1);
}
float4 Lit(MaterialLink i) {
    float facing = dot(unit(i.n), -unit(LightDir.xyz));
    float shade = smoothstep(-0.03, 0.06, facing);
    float3 tint = lerp(saturate(ToonColor.rgb), float3(1, 1, 1), shade);
    return float4(saturate(MatDifColor.rgb * tint + MatAmbColor.rgb * 0.25 + MatEmsColor.rgb), MatDifColor.a);
}
float2 SphereUV(MaterialLink i) {
    float3 vn = unit(mul(float4(i.n, 0), matRotate).xyz);
    return vn.xy * float2(0.5, -0.5) + 0.5;
}
float4 AddSurface(float4 base, float4 texel) {
    return base * saturate(texel * TexCMul + TexCAdd);
}
float4 AddSphere(float4 base, float4 texel) {
    float3 s = saturate((texel * SphCMul + SphCAdd).rgb);
    return float4(saturate(spadd ? base.rgb + s : base.rgb * s), base.a);
}
float4 PlainPS(MaterialLink i) : COLOR0 { return Lit(i); }
float4 SurfacePS(MaterialLink i) : COLOR0 { return AddSurface(Lit(i), tex2D(SurfaceTex, i.uv)); }
float4 Sphere1PS(MaterialLink i) : COLOR0 { return AddSphere(Lit(i), tex2D(SurfaceTex, SphereUV(i))); }
float4 Sphere2PS(MaterialLink i) : COLOR0 {
    return AddSphere(AddSurface(Lit(i), tex2D(SurfaceTex, i.uv)), tex2D(AuxTex, SphereUV(i)));
}
float4 Extra1PS(MaterialLink i) : COLOR0 { return Lit(i) * tex2D(SurfaceTex, i.secondaryUV); }
float4 Extra2PS(MaterialLink i) : COLOR0 {
    return AddSurface(Lit(i), tex2D(SurfaceTex, i.uv)) * tex2D(AuxTex, i.secondaryUV);
}
#define DTD_PASS(Technique, VS, PS) technique Technique { pass P0 { VertexShader = compile DTD_VS_PROFILE VS(); PixelShader = compile DTD_PS_PROFILE PS(); } }

DTD_PASS(ColorRenderTec, OutlineVS, OutlinePS)
DTD_PASS(ZValuePlotTec, DepthVS, DepthPS)
DTD_PASS(BufferShadowTec, NoUV, PlainPS)
DTD_PASS(BShadowTextureTec, OneUV, SurfacePS)
DTD_PASS(BShadowSphiaTec, NoUV, Sphere1PS)
DTD_PASS(BShadowSphiaTextureTec, OneUV, Sphere2PS)
DTD_PASS(BShadowTexCd2Tec, ExtraUV, Extra1PS)
DTD_PASS(BShadowTextureTexCd2Tec, BothUV, Extra2PS)
DTD_PASS(DiffuseBufferShadowTec, NoUV, PlainPS)
DTD_PASS(DiffuseBSTextureTec, OneUV, SurfacePS)
DTD_PASS(DiffuseBSSphiaTec, NoUV, Sphere1PS)
DTD_PASS(DiffuseBSSphiaTexTec, OneUV, Sphere2PS)
