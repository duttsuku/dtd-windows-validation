// Standalone OpenMP scheduling diagnostic using invented integer arithmetic.
// This is intentionally not an application workload or renderer benchmark.
#include <omp.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <stdexcept>
#include <vector>
#ifndef _OPENMP
#error Build with OpenMP enabled
#endif
using Clock=std::chrono::steady_clock;
using U32=std::uint32_t;
constexpr int MaxWorkers=4;
struct Counts { alignas(64) int items=0; int team=0; };
using Recorder=std::array<Counts,MaxWorkers>;
struct Case {const char* name; int groups; int width; int reps;};
constexpr Case cases[]={{"many_small",12,256,16},{"few_large",4,8192,8}};
struct Arm {std::vector<double> values;};
U32 rotate(U32 x,unsigned n) noexcept {return (x<<n)|(x>>(32-n));}
U32 item(int flat,int group,int index,unsigned seed,bool full) noexcept {
    U32 x=U32(flat)*0x9E3779B9u ^ U32(seed+19)*0xD1B54A35u;
    U32 y=U32(group+3)*0xA24BAED5u ^ U32(index+11)*0x7F4A7C15u;
    if(full) {
        // Both region layouts call this exact routine with the same arguments.
        for(unsigned j=0;j<50;++j){
            x=rotate(x+y+j,7)^0xD8AAB249u;
            y=rotate(y^x,11)+0x95AACC5Bu;
        }
    }
    return x ^ rotate(y,13);
}
void runLayout(Case shape,int requested,bool batched,bool full,unsigned seed,
               std::vector<U32>& output,std::vector<Recorder>& activity) {
    const int blocks=batched?1:shape.groups;
    for(int block=0;block<blocks;++block){
        const int lower=batched?0:block*shape.width;
        const int upper=batched?shape.groups*shape.width:lower+shape.width;
        // Store equal evidence in both layouts. Do not sum region-arm p95's.
#pragma omp parallel num_threads(requested)
        {
            const int tid=omp_get_thread_num();
            int local=0;
#pragma omp for schedule(static) nowait
            for(int j=lower;j<upper;++j){
                output[j]=item(j,j/shape.width,j%shape.width,seed,full);
                ++local;
            }
            if(tid>=0 && tid<MaxWorkers)
                activity[block][tid]={local,omp_get_num_threads()};
        } // includes native team entry, scheduling, loop and join.
    }
}
void verify(Case shape,int workers,bool batched,const std::vector<Recorder>& activity){
    const int blocks=batched?1:shape.groups;
    for(int b=0;b<blocks;++b){
        int total=0;
        for(int i=0;i<MaxWorkers;++i){
            const Counts& c=activity[b][i];
            if(i<workers){
                if(c.team!=workers||c.items<=0)throw std::runtime_error("requested team lacks real non-empty workers");
                total+=c.items;
            }else if(c.team||c.items)throw std::runtime_error("unexpected worker team");
        }
        if(total!=(batched?shape.groups*shape.width:shape.width))
            throw std::runtime_error("partition did not cover identical item count");
    }
}
U32 digest(const std::vector<U32>& a){
    U32 h=0x811C9DC5u;
    for(U32 x:a)h=(h^x)*0x01000193u;
    return h;
}
double quantile(std::vector<double> a,int p){
    std::sort(a.begin(),a.end());
    return a[(a.size()*p+99)/100-1];
}
int main(){try{
    omp_set_dynamic(0);
    const auto deadline=Clock::now()+std::chrono::seconds(21);
#if defined(_MSC_VER) && !defined(__clang__)
    constexpr const char* compiler="msvc";
#elif defined(__clang__)
    constexpr const char* compiler="clang";
#elif defined(__GNUC__)
    constexpr const char* compiler="gnu";
#else
    constexpr const char* compiler="other";
#endif
    std::printf("compiler=%s openmp_macro=%d reported_processors=%d "
        "application_measurement=0 displayed_fps_measured=0\n",compiler,_OPENMP,omp_get_num_procs());
    for(const Case shape:cases)for(int requested:{1,2,4})for(bool full:{false,true}){
        const int size=shape.groups*shape.width;
        std::vector<U32> output(size);
        std::vector<std::vector<U32>> expected(shape.reps+1,std::vector<U32>(size));
        std::vector<Recorder> activity(shape.groups);
        for(int step=0;step<=shape.reps;++step)
            for(int x=0;x<size;++x)
                expected[step][x]=item(x,x/shape.width,x%shape.width,unsigned(step+65),full);
        if(expected[1]==expected[2])throw std::runtime_error("kernel lacks change witness");
        for(bool layout:{false,true}){
            runLayout(shape,requested,layout,full,65,output,activity);
            verify(shape,requested,layout,activity);
            if(output!=expected[0])throw std::runtime_error("warm full output mismatch");
        }
        const U32 signature=digest(expected.back());
        for(int trial=1;trial<=3;++trial)for(int slot=0;slot<3;++slot){
            const bool batched=(slot==1);
            Arm a;
            a.values.reserve(shape.reps);
            for(int r=1;r<=shape.reps;++r){
                if(Clock::now()>=deadline)throw std::runtime_error("bounded deadline reached; partial trial invalid");
                std::fill(output.begin(),output.end(),0xEDDEAD10u);
                auto start=Clock::now();
                runLayout(shape,requested,batched,full,unsigned(r+65),output,activity);
                auto stop=Clock::now();
                const double elapsed=std::chrono::duration<double,std::micro>(stop-start).count();
                if(!(elapsed>0.0))throw std::runtime_error("unusable clock granularity");
                verify(shape,requested,batched,activity);
                if(output!=expected[r])throw std::runtime_error("whole output mismatch");
                a.values.push_back(elapsed);
            }
            std::printf("case=%s kernel=%s trial=%d arm=%s requested=%d nonempty=%d "
                "reps=%d groups=%d items=%d regions_per_frame=%d p50_us=%.3f p95_us=%.3f "
                "whole_output_match=1 digest=%08x\n",shape.name,full?"compute":"minimal",trial,
                slot==0?"A1":slot==1?"B":"A2",requested,requested,shape.reps,shape.groups,size,
                batched?1:shape.groups,quantile(a.values,50),quantile(a.values,95),static_cast<unsigned>(signature));
        }
    }
    std::puts("completed=1 exact=1 actual_nonempty=1");
    return 0;
}catch(const std::exception& e){std::fprintf(stderr,"FAIL: %s\n",e.what());return 1;}}

