#pragma once

// Standalone opt-in observer for one disposable Windows job. Do not include
// in product builds. The harness authenticates both input SHA and path.
#include <Windows.h>
#include <cstdio>
#include <cstdint>
#include <cwchar>
#include <limits>

#include "ResidualPhysicsFrame.hpp"
#include "mmd_app.hpp"
#include "model.hpp"
#include "physics_scene.hpp"
#include "physics_world.hpp"

namespace mikudancestudio::native_residual {
struct Row {
    dtd_diag::ResidualPhysicsResult result{};
    std::uint64_t q0{}, q1{};
    bool playing{};
    std::uint8_t mode{};
};

class Run {
    static constexpr unsigned cap = 16384;
    static constexpr DWORD path_size = 1024;
    std::uint64_t nonce_hi_{}, nonce_lo_{}, sequence_{};
    DWORD pid_{}, owner_{};
    std::uint64_t cpu0_{}, q0_{}, frequency_{};
    MMDApp* app_{};
    mdl::ModelRecord* model_{};
    int slot_{-1};
    bool armed_{}, consumed_{}, retired_{}, overflow_{}, cpu_valid_{};
    unsigned count_{};
    wchar_t path_[path_size]{}, output_[path_size]{};
    Row rows_[cap]{};
    Row pending_{};

    static std::uint64_t combine(FILETIME t) noexcept {
        return (static_cast<std::uint64_t>(t.dwHighDateTime)<<32) | t.dwLowDateTime;
    }
    static bool ui_cpu(std::uint64_t& out) noexcept {
        FILETIME create{}, exit{}, kernel{}, user{};
        if (GetThreadTimes(GetCurrentThread(),&create,&exit,&kernel,&user)==0) return false;
        const auto k=combine(kernel),u=combine(user);
        if (k>std::numeric_limits<std::uint64_t>::max()-u) return false;
        out=k+u;
        return true;
    }
    static std::uint64_t qpc() noexcept {
        LARGE_INTEGER q{};
        return QueryPerformanceCounter(&q) && q.QuadPart>0 ? static_cast<std::uint64_t>(q.QuadPart) : 0;
    }
    static bool env(const wchar_t* key, wchar_t* dst, DWORD n) noexcept {
        const auto v=GetEnvironmentVariableW(key,dst,n);
        return v>0 && v<n;
    }
    static bool hex(const wchar_t* b, std::uint64_t& value) noexcept {
        value=0;
        for (unsigned i=0;i!=16;++i) {
            const auto c=b[i]; unsigned v;
            if (c>=L'0' && c<=L'9') v=static_cast<unsigned>(c-L'0');
            else if (c>=L'a' && c<=L'f') v=10u+static_cast<unsigned>(c-L'a');
            else return false;
            value=(value<<4)|v;
        }
        return true;
    }
    static bool shape(const mdl::ModelRecord* m) noexcept {
        if (!m || m->morphCount!=2 || !m->morphs || m->boneCount!=1 ||
            m->boneMorphCount!=1 || !m->boneMorphTable || m->rigidCount || m->jointCount) return false;
        const auto& dummy=m->morphs[0];
        const auto& morph=m->morphs[1];
        return dummy.type==1 && dummy.offsetCount==0 && morph.type==2 && morph.boneCount==1 &&
               morph.boneEntries && morph.boneEntries[0].boneIndex==0 &&
               m->boneMorphTable[0].boneIndex==0;
    }
    bool live(const void* a) const noexcept {
        return armed_ && consumed_ && !retired_ && model_ && a==app_ &&
               GetCurrentThreadId()==owner_ && slot_>=0 && app_->ModelSlot(slot_)==model_ &&
               shape(model_);
    }
    const void* world() const noexcept {
        if (!app_ || !app_->Physics() || !app_->Physics()->world) return nullptr;
        // scene_create.cpp allocates exactly PhysicsWorld for the sole app scene.
        return static_cast<const PhysicsWorld*>(app_->Physics()->world);
    }
    static dtd_diag::BoneMorphObservation read(const void* model) noexcept {
        auto& s=instance();
        const auto* m=static_cast<const mdl::ModelRecord*>(model);
        if (!s.live(s.app_) || m!=s.model_) return {model,0,1,false,0.0f};
        return {model,1,1,true,m->morphs[1].value};
    }
    static bool start(const void* app, dtd_diag::ResidualCapture& c) noexcept {
        auto& s=instance();
        if (!s.live(app)) return false;
        if (s.count_>=cap || s.sequence_==std::numeric_limits<std::uint64_t>::max()) {
            s.overflow_=true; return false;
        }
        if (!s.sequence_) {
            s.q0_=qpc();
            s.cpu_valid_=ui_cpu(s.cpu0_);
        }
        c.id={s.nonce_hi_,s.nonce_lo_,++s.sequence_,s.pid_,s.owner_};
        c.world=s.world();
        c.owned_morph=dtd_diag::BoneMorphFixture{s.model_,1,1}; // one epoch for sole first admitted load
        c.read_morph=&read;
        s.pending_={};
        s.pending_.q0=qpc();
        s.pending_.playing=s.app_->PlaybackActive()!=0;
        s.pending_.mode=s.model_->physicsMode;
        return true;
    }
    static bool current(const void* app, const dtd_diag::ResidualCapture& c) noexcept {
        auto& s=instance();
        return s.live(app) && c.world==s.world() && s.pending_.mode==s.model_->physicsMode &&
               s.pending_.playing==(s.app_->PlaybackActive()!=0);
    }
    static void emit(const dtd_diag::ResidualPhysicsResult& r) noexcept {
        auto& s=instance();
        if (s.count_>=cap || s.count_+1!=r.id.frame_sequence) {s.overflow_=true;return;}
        s.pending_.result=r;
        s.pending_.q1=qpc();
        if (!s.pending_.q0 || s.pending_.q1<=s.pending_.q0) s.overflow_=true;
        s.rows_[s.count_++]=s.pending_;
    }
    static constexpr dtd_diag::ResidualPhysicsSource callbacks_{&start,&current,&emit};

    static bool write(HANDLE file, const char* value, int size, std::size_t capacity) noexcept {
        if (size<=0 || static_cast<std::size_t>(size)>=capacity) return false;
        DWORD written{};
        return WriteFile(file,value,static_cast<DWORD>(size),&written,nullptr)!=0 &&
               written==static_cast<DWORD>(size);
    }

public:
    static Run& instance() noexcept { static Run run; return run; }

    void configure(MMDApp* app) noexcept {
        if (armed_ || consumed_) return;
        wchar_t hosted[32]{}, actions[8]{}, nonce[33]{};
        LARGE_INTEGER f{};
        if (!env(L"GITHUB_ACTIONS",actions,8) || std::wcscmp(actions,L"true") ||
            !env(L"RUNNER_ENVIRONMENT",hosted,32) || std::wcscmp(hosted,L"github-hosted") ||
            !env(L"DTD_RESIDUAL_NONCE",nonce,33) || std::wcslen(nonce)!=32 ||
            !hex(nonce,nonce_hi_) || !hex(nonce+16,nonce_lo_) || !(nonce_hi_||nonce_lo_) ||
            !env(L"DTD_RESIDUAL_OWNED_PMX",path_,path_size) ||
            !env(L"DTD_RESIDUAL_OUTPUT",output_,path_size) ||
            !QueryPerformanceFrequency(&f) || f.QuadPart<=0) return;
        DWORD image_pid{};
        const auto win_tid=GetWindowThreadProcessId(static_cast<HWND>(app->Hwnd()),&image_pid);
        if (image_pid!=GetCurrentProcessId() || win_tid!=GetCurrentThreadId()) return;
        app_=app;pid_=image_pid;owner_=win_tid;frequency_=static_cast<std::uint64_t>(f.QuadPart);
        armed_=true;
    }

    void before_load(MMDApp* app) noexcept {
        configure(app);
        if (consumed_) retire();
    }

    void after_load(MMDApp* app, const wchar_t* file, int slot, mdl::ModelRecord* model) noexcept {
        if (!armed_ || consumed_ || app!=app_ || GetCurrentThreadId()!=owner_ || !file ||
            CompareStringOrdinal(file,-1,path_,-1,TRUE)!=CSTR_EQUAL ||
            slot<0 || slot>=kModelSlotCount || app->ModelSlot(slot)!=model || !shape(model)) return;
        for (int i=0; i<kModelSlotCount; ++i)
            if (i!=slot && app->ModelSlot(i)) return;
        consumed_=true;slot_=slot;model_=model;
        dtd_diag::ResidualPhysicsSource::installed=&callbacks_;
    }

    void retire_if(const mdl::ModelRecord* model) noexcept { if (model_ && model_==model) retire(); }
    void retire() noexcept {
        retired_=true;
        model_=nullptr;
        dtd_diag::ResidualPhysicsSource::installed=nullptr;
    }

    void finish() noexcept {
        dtd_diag::ResidualPhysicsSource::installed=nullptr;
        if (!armed_ || !consumed_ || GetCurrentThreadId()!=owner_) return;
        const std::uint64_t q1=qpc();
        std::uint64_t cpu1{};
        const bool valid_cpu=cpu_valid_ && ui_cpu(cpu1) && cpu1>=cpu0_;
        const auto file=CreateFileW(output_,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if (file==INVALID_HANDLE_VALUE) return;
        char line[512];
        const auto fmt=[](std::uint64_t n){return static_cast<unsigned long long>(n);};
        bool ok=write(file,line,std::snprintf(line,sizeof line,
          "DTD_PHYS/1,%016llx%016llx,%lu,%lu,%llu,%llu,%llu,%d,%llu,%u,%d\n",
          fmt(nonce_hi_),fmt(nonce_lo_),static_cast<unsigned long>(pid_),static_cast<unsigned long>(owner_),
          fmt(frequency_),fmt(q0_),fmt(q1),valid_cpu?1:0,valid_cpu?fmt(cpu1-cpu0_):0ull,
          count_,overflow_?1:0),sizeof line);
        for (unsigned i=0;ok && i<count_;++i) {
            const auto& row=rows_[i];const auto& r=row.result;
            ok=write(file,line,std::snprintf(line,sizeof line,
             "F,%llu,%llu,%llu,%d,%d,%u,%d,%u,%u,%d,%llu,%llu,%08x,%08x,%d,%u,%u,%u,%u\n",
             fmt(r.id.frame_sequence),fmt(row.q0),fmt(row.q1),r.completed?1:0,row.playing?1:0,
             static_cast<unsigned>(row.mode),r.bullet_available?1:0,
             static_cast<unsigned>(r.api_calls),static_cast<unsigned>(r.substeps),r.morph_available?1:0,
             fmt(r.morph.before.epoch),fmt(r.morph.after.epoch),r.morph.before.bits,r.morph.after.bits,
             r.morph.input_changed?1:0,static_cast<unsigned>(r.morph.calls),
             static_cast<unsigned>(r.morph.completed_recalculations),
             static_cast<unsigned>(r.morph.reset_records),static_cast<unsigned>(r.morph.direct_accumulations)),
             sizeof line);
        }
        if (ok) (void)write(file,"END\n",4,5);
        (void)CloseHandle(file);
    }
};
} // namespace mikudancestudio::native_residual
