#pragma once
#include <array>
#include <cstdint>
#include <cstddef>

namespace dtd_leaf {
using U=std::uint64_t;
enum Group:unsigned {Warp,Dx9,Ntdll,Vcomp,Dtd,Dxgi,Other,Unknown,N};
struct T {
    U id{},start{},end{};
    unsigned births{},deaths{};
    bool foreign{};
    std::array<U,17> per_module{}; // last slot unmapped
};
struct M {
    U base{},size{};
    unsigned group{},confidence{};
    unsigned pre_phase_loads{},pre_phase_edges{};
    bool exact{};
};
struct Aggregates {
    std::array<U,N> trusted{},candidate{};
    U unknown{},ineligible{},observed{};
    unsigned proof_modules{},candidate_modules{},good_generations{};
};
struct Gate {
    U app{},trace_begin{},trace_end{},lo{},hi{};
    std::array<T,16> tids{};
    std::array<M,16> mods{};
    unsigned nt{},nm{};
    U observed{};
    bool valid() const {
        if(!app||!trace_begin||trace_begin>=lo||lo>=hi||hi>=trace_end||!nt||nt>tids.size()||nm>mods.size())return false;
        for(unsigned i=0;i<nt;i++) {
            if(!tids[i].id||tids[i].id>UINT32_MAX)return false;
            for(unsigned j=0;j<i;j++)if(tids[i].id==tids[j].id)return false;
        }
        for(unsigned i=0;i<nm;i++) {
            const auto& a=mods[i];
            if(!a.base||!a.size||a.size>128*1024*1024||a.base+a.size<=a.base||a.group>=Unknown||
               a.confidence<1||a.confidence>2)return false;
            for(unsigned j=0;j<i;j++) {
                const auto& b=mods[j];
                if(a.base<b.base+b.size&&b.base<a.base+a.size)return false;
            }
        }
        return true;
    }
    T* target(U t) {
        for(unsigned i=0;i<nt;i++)if(tids[i].id==t)return &tids[i];
        return nullptr;
    }
    void lifetime(U q,U p,U t,bool begin) {
        auto* v=target(t);
        if(!v||q<trace_begin||q>=trace_end)return;
        if(p!=app){v->foreign=true;return;}
        if(begin){++v->births;v->start=q;}
        else{++v->deaths;v->end=q;}
    }
    void image(U q,U p,U base,U size,bool load) {
        if(p!=app||q<trace_begin||q>=hi)return;
        for(unsigned i=0;i<nm;i++) {
            auto& a=mods[i];
            // Reject overlapping loads too, even if their start bases differ.
            if(base!=a.base&&(!size||base+size<=base||base+size<=a.base||base>=a.base+a.size))continue;
            ++a.pre_phase_edges;
            if(load&&q<lo&&base==a.base&&size==a.size)++a.pre_phase_loads;
        }
    }
    void profile(U q,U tid,U ip) {
        auto* v=target(tid);
        if(!v||q<lo||q>=hi)return;
        ++observed;
        for(unsigned i=0;i<nm;i++) {
            const auto& m=mods[i];
            if(m.base<=ip&&ip<m.base+m.size){++v->per_module[i];return;}
        }
        ++v->per_module.back();
    }
    Aggregates finish() const {
        Aggregates o{};
        o.observed=observed;
        for(unsigned i=0;i<nm;i++) {
            const auto& m=mods[i];
            if(m.pre_phase_loads==1&&m.pre_phase_edges==1) {
                if(m.confidence==2)++o.proof_modules;else ++o.candidate_modules;
            }
        }
        for(unsigned i=0;i<nt;i++) {
            const auto& v=tids[i];
            // This conservative first fallback requires one distinct
            // generation covering the entire stopped interval.
            const bool eligible=!v.foreign&&v.births==1&&v.deaths==1&&v.start<lo&&v.end>=hi;
            if(eligible)++o.good_generations;
            for(unsigned j=0;j<nm;j++) {
                const auto& m=mods[j];const auto c=v.per_module[j];
                if(!eligible)o.ineligible+=c;
                else if(m.pre_phase_edges!=1||m.pre_phase_loads!=1)o.unknown+=c;
                else if(m.confidence==2)o.trusted[m.group]+=c;
                else o.candidate[m.group]+=c;
            }
            if(eligible)o.unknown+=v.per_module.back();
            else o.ineligible+=v.per_module.back();
        }
        return o;
    }
};
}
