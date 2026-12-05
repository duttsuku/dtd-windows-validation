// Held standalone diagnostic. Place at source root; requires only stock header.
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <Windows.h>
#else
#include <ctime>
#endif
#include "src/model/keyframe_common.hpp"
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
namespace mdl=mikudancestudio::mdl;
namespace kfa=mikudancestudio::kfa;
constexpr unsigned keyN=301, cap=32, rep=64;
static_assert(keyN<=mdl::kDisplayKeyCapacity);
#ifdef _MSC_VER
#define NOINLINE __declspec(noinline)
#else
#define NOINLINE __attribute__((noinline))
#endif
void need(bool ok,const char* key){if(!ok)throw std::runtime_error(key);}
std::uint64_t threadNs(){
#ifdef _WIN32
    FILETIME c{},e{},k{},u{};
    bool ok=GetThreadTimes(GetCurrentThread(),&c,&e,&k,&u)!=0;
    auto ns=[](FILETIME v){return ((std::uint64_t(v.dwHighDateTime)<<32)|v.dwLowDateTime)*100;};
    need(ok,"thread_clock");return ns(k)+ns(u);
#else
    timespec t{};
    need(clock_gettime(CLOCK_THREAD_CPUTIME_ID,&t)==0,"thread_clock");
    return std::uint64_t(t.tv_sec)*1000000000u+std::uint64_t(t.tv_nsec);
#endif
}
struct Sample {
    unsigned count;bool flip;
    std::unique_ptr<mdl::ModelRecord> m=std::make_unique<mdl::ModelRecord>();
    std::array<mdl::DisplayKey,keyN> keys{};
    std::array<std::array<mdl::BoneReference,cap>,keyN> pairs{};
    std::array<std::array<std::uint8_t,2>,keyN> bits{};
    std::array<mdl::BoneOrderEntry,cap> out{};
    std::array<mdl::IkChain,2> ik{};
    Sample(unsigned n,bool changing):count(n),flip(changing){
        need(n<=cap,"selector_count");
        m->boneOrderCount=n; m->boneOrderTable=out.data();
        m->ikChainCount=2; m->ikChains=ik.data();m->displayKeys=keys.data();
        m->displayTrackActive=1;
        for(unsigned k=0;k<keyN;++k){
            auto& row=keys[k];
            row.frame=k; row.previous=k?k-1:0;row.next=k+1<keyN?k+1:0;
            row.visible=1;row.allocated=1;
            bits[k]={1,static_cast<std::uint8_t>(k%2)};
            mdl::IkStates(row)=bits[k].data();
            mdl::SelectorStates(row)=pairs[k].data();
            for(unsigned j=0;j<count;++j)pairs[k][j]={1,static_cast<int>(2*j+(flip?k%2:0))};
        }
        for(unsigned j=0;j<count;++j)out[j].boneIndex=static_cast<int>(j)-1;
    }
    bool trusted() const {
        if(count>cap||m->boneOrderCount!=count||m->boneOrderTable!=out.data()||
           m->ikChainCount!=2||m->ikChains!=ik.data()||m->displayKeys!=keys.data()||m->displayTrackActive!=1)return false;
        for(unsigned k=0;k<keyN;++k){
            const auto& x=keys[k];
            // Strictly generated linear chain only: prevents OOB, cycles, null payloads before stock.
            if(x.frame!=k||x.previous!=(k?k-1:0)||x.next!=(k+1<keyN?k+1:0)||
               x.visible!=1||!x.allocated||x.ikStates!=bits[k].data()||x.selectorStates!=pairs[k].data()||
               bits[k][0]!=1||bits[k][1]!=k%2)return false;
            for(unsigned j=0;j<count;++j)
                if(pairs[k][j].modelIndex!=1||pairs[k][j].boneIndex!=static_cast<int>(2*j+(flip?k%2:0)))return false;
        }
        return true;
    }
};
enum class Kind { Between,Exact,Terminal };
NOINLINE void stock(Sample& s,unsigned k,Kind kind){
    // Replays the stock display branch's exact parameters; the app frame loop is not invoked.
    const unsigned chosen=kind==Kind::Between?k-1:k;
    kfa::CopyIkDisplayFlags(s.m.get(),s.keys[chosen]);
    if(kind==Kind::Terminal)
        kfa::RefreshIkSelectors(s.m.get(),s.keys.data(),chosen,chosen,false,0,0);
    else
        kfa::RefreshIkSelectors(s.m.get(),s.keys.data(),chosen,chosen,true,k,k);
}
void oracle(const Sample& s,unsigned k,Kind kind){
    const unsigned chosen=kind==Kind::Between?k-1:k;
    need(s.ik[0].enabled==1&&s.ik[1].enabled==chosen%2,"IK bit mismatch");
    for(unsigned j=0;j<s.count;++j){
        const auto& v=s.out[j];
        const auto end=!s.flip||kind==Kind::Terminal?0u:(kind==Kind::Between?k:k+1);
        need(v.boneIndex==static_cast<int>(j)-1&&v.linkedModel==1&&
               v.linkedBone==static_cast<int>(2*j+(s.flip?chosen%2:0))&&
               v.windowStart==(s.flip?chosen:0u)&&v.windowEnd==end,"selector oracle mismatch");
    }
}
void negatives() {
    {Sample s(4,false);s.keys[17].next=17;need(!s.trusted(),"cycle must refuse");}
    {Sample s(4,true);s.keys[17].previous=keyN;need(!s.trusted(),"bad index must refuse");}
    {Sample s(4,true);s.keys[17].selectorStates=nullptr;need(!s.trusted(),"missing row must refuse");}
}
void task(unsigned n,bool flip,bool time){
    Sample s(n,flip);need(s.trusted(),"fixture preflight");
    for(unsigned k=1;k<keyN-1;++k){
        stock(s,k,Kind::Between);oracle(s,k,Kind::Between);
        stock(s,k,Kind::Exact);oracle(s,k,Kind::Exact);
    }
    stock(s,keyN-1,Kind::Terminal);oracle(s,keyN-1,Kind::Terminal);
    if(!time){
        std::cout<<"profile="<<(flip?"alternating":"stable")<<" selectors="<<n;
        const std::uint64_t links=std::uint64_t(n)*(flip?keyN-3:(keyN-2)*(keyN-2));
        std::cout<<" derived_links="<<links<<" between_calls="<<keyN-2<<"\n";
        return;
    }
    const auto c=threadNs();const auto w=std::chrono::steady_clock::now();
    for(unsigned pass=0;pass<rep;++pass)for(unsigned k=1;k<keyN-1;++k){
       stock(s,k,Kind::Between);std::atomic_signal_fence(std::memory_order_seq_cst);
    }
    const auto end=std::chrono::steady_clock::now();const auto stop=threadNs();
    oracle(s,keyN-2,Kind::Between);
    need(stop>=c,"nonmonotonic CPU");
    auto ns=std::chrono::duration_cast<std::chrono::nanoseconds>(end-w).count();
    need(ns>0,"nonmonotonic wall");
    std::cout<<"profile="<<(flip?"alternating":"stable")<<" selectors="<<n<<" called="<<rep*(keyN-2)<<" wall_ns="<<ns<<" measured_thread_cpu_ns="<<(stop-c)
        <<" cpu_resolved="<<(stop>c?1:0)<<"\n"; // unresolved zero is not speed.
}
}
int main(int argc,char** argv){
    try{
        need(argc==2||argc==3,"choose count-only or timing-only");
        const bool reverse=argc==3;
        if(reverse)need(std::string(argv[2])=="--reverse","order");
        std::string mode=argv[1];
        need(mode=="--count-only"||mode=="--timing-only","mode");
        negatives();
        for(unsigned n:{0u,4u,32u})for(bool flip:{reverse,!reverse})task(n,flip,mode=="--timing-only");
        std::cout<<"PASS held stock typed display/selector ruler; no actual app/IK solve\n";
        return 0;
    }catch(const std::exception& e){std::cerr<<"REJECT "<<e.what()<<"\n";return 2;}
}
