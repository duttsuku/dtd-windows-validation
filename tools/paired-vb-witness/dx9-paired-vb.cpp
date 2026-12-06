// Standalone owned/synthetic D3D9 paired-VB transport witness, not DTD.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d3d9.h>
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <exception>
#include <stdexcept>
#include <vector>
constexpr UINT W=512,H=384, MainTri=1024,EdgeTri=1024,HudTri=8;
constexpr DWORD Fvf=D3DFVF_XYZRHW|D3DFVF_DIFFUSE;
constexpr D3DCOLOR Bg=0xff103050;
struct V { float x,y,z,rhw; DWORD rgb; };
static_assert(sizeof(V)==20);
template<class T> struct Com {
    T* p=nullptr;
    Com()=default;
    Com(const Com&)=delete;
    Com& operator=(const Com&)=delete;
    ~Com(){ if(p) p->Release(); }
    T** out(){ if(p) throw std::logic_error("already allocated"); return &p; }
    T* operator->() const {return p;}
};
struct Window {
    HWND p=nullptr;
    ~Window(){if(p) DestroyWindow(p);}
};
void ck(HRESULT hr,const char* n){
    if(FAILED(hr)){std::fprintf(stderr,"%s failed: 0x%08lx\n",n,(unsigned long)hr);throw std::runtime_error(n);}
}
long long ticks(){LARGE_INTEGER t{}; if(!QueryPerformanceCounter(&t))throw std::runtime_error("QPC failed");return t.QuadPart;}
struct Samples {std::vector<long long> lock, submit;long long frame=0,tail=0;};
enum class Mode{Managed,Mixed,Dynamic};
const char* name(Mode m) {switch(m){case Mode::Managed:return "managed";case Mode::Mixed:return "main_only";default:return "paired_plus_hud";}}
class Arm {
    IDirect3DDevice9* d;
    Mode m;
    Com<IDirect3DVertexBuffer9> a,b,c;
    Com<IDirect3DSurface9> rt, sys;
    std::array<std::vector<V>,3> verts;
    void create(Com<IDirect3DVertexBuffer9>& v,UINT n,bool dy){
        ck(d->CreateVertexBuffer(n*3*sizeof(V),D3DUSAGE_WRITEONLY|(dy?D3DUSAGE_DYNAMIC:0),
            Fvf,dy?D3DPOOL_DEFAULT:D3DPOOL_MANAGED,v.out(),nullptr),"CreateVertexBuffer");
    }
    void update(IDirect3DVertexBuffer9* v,UINT i,bool dy){
        void* out=nullptr;
        const UINT len=static_cast<UINT>(verts[i].size()*sizeof(V));
        ck(v->Lock(0,len,&out,dy?D3DLOCK_DISCARD:0),"Lock");
        if(!out){ck(v->Unlock(),"Unlock null");throw std::runtime_error("null lock");}
        std::memcpy(out,verts[i].data(),len);
        ck(v->Unlock(),"Unlock");
    }
    void draw(IDirect3DVertexBuffer9* v,UINT n){
        ck(d->SetStreamSource(0,v,0,sizeof(V)),"SetStreamSource");
        ck(d->DrawPrimitive(D3DPT_TRIANGLELIST,0,n),"DrawPrimitive");
    }
public:
    Arm(IDirect3DDevice9* dev,Mode mode):d(dev),m(mode) {
        create(a,MainTri,m!=Mode::Managed);
        create(b,EdgeTri,m==Mode::Dynamic);
        create(c,HudTri,m==Mode::Dynamic);
        ck(d->CreateRenderTarget(W,H,D3DFMT_X8R8G8B8,D3DMULTISAMPLE_NONE,0,FALSE,rt.out(),nullptr),"CreateRenderTarget");
        ck(d->CreateOffscreenPlainSurface(W,H,D3DFMT_X8R8G8B8,D3DPOOL_SYSTEMMEM,sys.out(),nullptr),"CreateOffscreenPlainSurface");
        ck(d->SetDepthStencilSurface(nullptr),"SetDepthStencilSurface");
        ck(d->SetRenderTarget(0,rt.p),"SetRenderTarget");
        ck(d->SetFVF(Fvf),"SetFVF");
        ck(d->SetRenderState(D3DRS_ZENABLE,FALSE),"ZENABLE");
        ck(d->SetRenderState(D3DRS_LIGHTING,FALSE),"LIGHTING");
        ck(d->SetRenderState(D3DRS_CULLMODE,D3DCULL_NONE),"CULLMODE");
        ck(d->SetRenderState(D3DRS_ALPHABLENDENABLE,FALSE),"ALPHABLENDENABLE");
        ck(d->SetTextureStageState(0,D3DTSS_COLOROP,D3DTOP_SELECTARG1),"COLOROP");
        ck(d->SetTextureStageState(0,D3DTSS_COLORARG1,D3DTA_DIFFUSE),"COLORARG1");
        for(UINT i=0;i<3;++i)verts[i].resize(3*(i==0?MainTri:i==1?EdgeTri:HudTri));
    }
    void frame(UINT seq,Samples* s){
        // Every byte, including HUD, written on every arm. Deterministic motion.
        for(UINT i=0;i<3;++i)for(UINT j=0;j<verts[i].size()/3;++j){
            float x=float(4+(j%64)*7+((seq+i)%5));
            float y=float(4+(j/64)*8+i*112+(seq%3));
            if(i==1){x+=2;y+=3;}
            const DWORD color=0xff000000u|((i+1)<<20)|((j*13+seq*7)&0xffffu);
            verts[i][3*j]={x,y,0.5f,1.f,color};
            verts[i][3*j+1]={x+4.f,y,0.5f,1.f,color};
            verts[i][3*j+2]={x,y+4.f,0.5f,1.f,color};
        }
        auto t=s?ticks():0;
        update(a.p,0,m!=Mode::Managed);
        update(b.p,1,m==Mode::Dynamic);
        update(c.p,2,m==Mode::Dynamic);
        auto u=s?ticks():0;
        ck(d->Clear(0,nullptr,D3DCLEAR_TARGET,Bg,1.f,0),"Clear");
        ck(d->BeginScene(),"BeginScene");
        draw(a.p,MainTri);draw(b.p,EdgeTri);draw(c.p,HudTri);
        ck(d->EndScene(),"EndScene");
        if(s){auto end=ticks();s->lock.push_back(u-t);s->submit.push_back(end-u);}
    }
    std::vector<std::uint32_t> screenshot(long long* tail=nullptr){
        const auto t=ticks();
        ck(d->GetRenderTargetData(rt.p,sys.p),"GetRenderTargetData");
        if(tail)*tail=ticks()-t;
        std::vector<std::uint32_t> rgb(std::size_t(W)*H);
        D3DLOCKED_RECT r{};
        ck(sys->LockRect(&r,nullptr,D3DLOCK_READONLY),"LockRect");
        if(!r.pBits || r.Pitch<static_cast<INT>(W*sizeof(std::uint32_t))){
            ck(sys->UnlockRect(),"UnlockRect bad");throw std::runtime_error("bad readback");
        }
        for(UINT y=0;y<H;++y){
            auto* row=rgb.data()+std::size_t(y)*W;
            std::memcpy(row,static_cast<const BYTE*>(r.pBits)+std::size_t(y)*r.Pitch,W*sizeof(*row));
            for(UINT x=0;x<W;++x)row[x]&=0xffffffu; // X8 unused, never compare that byte
        }
        ck(sys->UnlockRect(),"UnlockRect");
        return rgb;
    }
};
void run(IDirect3DDevice9* d,Mode m,double msPerTick,
    std::vector<std::uint32_t>& first,std::vector<std::uint32_t>& second,bool timed=true){
    Com<IDirect3DSurface9> original;
    ck(d->GetRenderTarget(0,original.out()),"GetRenderTarget");
    {
        Arm a(d,m);
        a.frame(7,nullptr);auto p=a.screenshot();
        a.frame(8,nullptr);auto q=a.screenshot();
        for(const auto* img:{&p,&q}){
            const DWORD colors[3]={0x100000,0x200000,0x300000};
            for(unsigned i=0;i<3;++i){
                const auto n=std::count_if(img->begin(),img->end(),[&](DWORD px){return (px&0xff0000u)==colors[i];});
                if(n<(i==2?20:1000))throw std::runtime_error("missing draw family");
            }
        }
        if(p==q)throw std::runtime_error("no animation");
        if(first.empty()){first=p;second=q;}
        if(first!=p || second!=q)throw std::runtime_error("whole RGB mismatch");
        if(timed){
            Samples s; constexpr UINT frames=180;
            s.lock.reserve(frames);s.submit.reserve(frames);
            for(UINT i=0;i<24;++i)a.frame(i,nullptr);
            a.screenshot(); // drain warmup; no timed per-frame readback
            auto start=ticks();for(UINT i=0;i<frames;++i)a.frame(i,&s);
            s.frame=ticks()-start;
            a.screenshot(&s.tail); // includes fixed readback and queued tail, not pure GPU time
            const auto p95=[&](std::vector<long long>& v){
                std::sort(v.begin(),v.end());return double(v[(v.size()*95+99)/100-1])*msPerTick;
            };
            std::printf("arm=%s frames=%u lock_p95_ms=%.5f submit_p95_ms=%.5f frame_avg_ms=%.5f terminal_readback_ms=%.5f plus_tail_ms_per_frame=%.5f rgb_match=1\n",
                name(m),frames,p95(s.lock),p95(s.submit),s.frame*msPerTick/frames,s.tail*msPerTick,
                (s.frame+s.tail)*msPerTick/frames);
        }
        ck(d->SetStreamSource(0,nullptr,0,0),"Unbind stream");
        ck(d->SetRenderTarget(0,original.p),"Restore render target");
    }
}
int main(){try{
    Window w;
    w.p=CreateWindowExW(0,L"STATIC",L"DTD DX9 synthetic paired VB",WS_OVERLAPPEDWINDOW,
        CW_USEDEFAULT,CW_USEDEFAULT,W,H,nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
    if(!w.p)throw std::runtime_error("CreateWindowEx");
    Com<IDirect3D9> dx; dx.p=Direct3DCreate9(D3D_SDK_VERSION);
    if(!dx.p)throw std::runtime_error("Direct3DCreate9");
    D3DADAPTER_IDENTIFIER9 ident{};
    ck(dx->GetAdapterIdentifier(D3DADAPTER_DEFAULT,0,&ident),"GetAdapterIdentifier");
    std::printf("adapter_vendor=%04lx adapter_device=%04lx device_type_request=HAL physical_gpu_proven=0\n",
        (unsigned long)ident.VendorId,(unsigned long)ident.DeviceId);
    D3DPRESENT_PARAMETERS pp{};
    pp.BackBufferWidth=W;pp.BackBufferHeight=H;pp.BackBufferFormat=D3DFMT_UNKNOWN;
    pp.BackBufferCount=1;pp.SwapEffect=D3DSWAPEFFECT_DISCARD;pp.hDeviceWindow=w.p;pp.Windowed=TRUE;
    pp.PresentationInterval=D3DPRESENT_INTERVAL_IMMEDIATE;
    const D3DPRESENT_PARAMETERS requested=pp;
    Com<IDirect3DDevice9> d;
    ck(dx->CreateDevice(D3DADAPTER_DEFAULT,D3DDEVTYPE_HAL,w.p,
        D3DCREATE_HARDWARE_VERTEXPROCESSING,&pp,d.out()),"CreateDevice HAL");
    LARGE_INTEGER qpc{};
    if(!QueryPerformanceFrequency(&qpc)||qpc.QuadPart<=0)throw std::runtime_error("bad QPC");
    const double scale=1000.0/double(qpc.QuadPart);
    std::vector<std::uint32_t> first,second;
    // Closest managed baselines on both ends; main-only arm detects moved cost.
    for(auto m:{Mode::Managed,Mode::Mixed,Mode::Dynamic,Mode::Mixed,Mode::Managed})run(d.p,m,scale,first,second);
    auto resetParameters=requested;  // CreateDevice and Reset are in/out calls.
    ck(d->Reset(&resetParameters),"Reset after releasing all default-pool VBs and RT");
    run(d.p,Mode::Managed,scale,first,second,false);
    run(d.p,Mode::Dynamic,scale,first,second,false);
    std::puts("whole_rgb_matches=1 nonempty_main_edge_hud=1 motion_witness=1 reset_recreate_matches=1 presented_frames=0");
    return 0;
}catch(const std::exception& e){std::fprintf(stderr,"FAIL: %s\n",e.what());return 1;}}

