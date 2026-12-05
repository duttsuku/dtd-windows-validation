#pragma once
#include <Windows.h>
#include <array>
#include <cstdint>
#include "mikudancestudio/model.hpp"
#include "mikudancestudio/clipboard_layout.hpp"

namespace mikudancestudio {
class VmdTailTrial {
    static constexpr unsigned Cap=1024;
    struct Hint { std::uint32_t slot{}, frame{}, pred{}, head{}; };
    std::array<Hint,Cap> hints_{};
    inline static thread_local VmdTailTrial* active_=nullptr;
    mdl::ModelRecord* model_{};
    mdl::BoneKey* keys_{};
    const mdl::BoneRecord* bones_{};
    unsigned count_{};
    DWORD thread_{};
    bool enabled_{}, linked_{}, permitted_{};

    bool current(const mdl::ModelRecord* m,unsigned b) const noexcept {
        return enabled_ && active_==this && GetCurrentThreadId()==thread_ &&
               m==model_ && m->boneKeys==keys_ && m->boneTable==bones_ &&
               m->boneCount==count_ && b<count_;
    }
public:
    explicit VmdTailTrial(mdl::ModelRecord* m) noexcept {
        if (active_) { invalidate_active(); return; }
        wchar_t v[2]{};
        if (GetEnvironmentVariableW(L"DTD_VMD_TAIL_HINT",v,2)!=1 || v[0]!=L'1' ||
            !m || !m->boneKeys || !m->boneTable || !m->boneCount || m->boneCount>Cap) return;
        model_=m; keys_=m->boneKeys; bones_=m->boneTable; count_=m->boneCount;
        thread_=GetCurrentThreadId(); active_=this; permitted_=linked_=true;
    }
    ~VmdTailTrial() { if (linked_) active_=nullptr; }
    VmdTailTrial(const VmdTailTrial&)=delete;
    VmdTailTrial& operator=(const VmdTailTrial&)=delete;
    static void invalidate_active() noexcept {
        if (active_) active_->enabled_=active_->permitted_=false;
    }
    void admit(mdl::ModelRecord* m,unsigned records) noexcept {
        if (!linked_ || !permitted_ || active_!=this || GetCurrentThreadId()!=thread_ ||
            m!=model_ || m->boneKeys!=keys_ || m->boneTable!=bones_ ||
            m->boneCount!=count_ || m->physicsMode!=2 || m->searchCursor!=static_cast<int>(count_) ||
            records<2 || records>32768 || count_>=mdl::kBoneKeyCapacity ||
            records>=mdl::kBoneKeyCapacity-count_) return;
        // Fresh head topology only. The next 'records' slots are sufficient
        // because even an insertion consumes at most one slot per source key.
        for (unsigned i=0; i<count_+records; ++i)
            if (keys_[i].frame || keys_[i].next || keys_[i].previous ||
                (i>=count_ && keys_[i].allocated)) return;
        enabled_=true;
    }
    void forget(const mdl::ModelRecord* m,unsigned b) noexcept {
        if (current(m,b)) hints_[b]={};
    }
    int lookup(const mdl::ModelRecord* m,unsigned b,std::uint32_t wanted) noexcept {
        if (!current(m,b)) return -1;
        const Hint h=hints_[b];
        if (h.slot<count_ || h.slot>=mdl::kBoneKeyCapacity ||
            h.pred>=mdl::kBoneKeyCapacity || h.pred==h.slot || wanted<=h.frame ||
            keys_[b].frame!=h.head || keys_[h.slot].frame!=h.frame ||
            keys_[h.slot].next!=0 || keys_[h.slot].previous!=h.pred ||
            keys_[h.pred].next!=h.slot || keys_[h.pred].frame>=h.frame) {
            hints_[b]={}; return -1;
        }
        return static_cast<int>(h.slot);
    }
    void appended(const mdl::ModelRecord* m,unsigned b,unsigned slot,unsigned pred,
                  std::uint32_t frame,bool ordered) noexcept {
        if (!current(m,b)) return;
        hints_[b]={};
        if (!ordered || slot<count_ || slot>=mdl::kBoneKeyCapacity ||
            pred>=mdl::kBoneKeyCapacity || pred==slot ||
            keys_[slot].frame!=frame || keys_[slot].next!=0 ||
            keys_[slot].previous!=pred || keys_[pred].next!=slot ||
            keys_[pred].frame>=frame) return;
        hints_[b]={slot,frame,pred,keys_[b].frame};
    }
    bool usable(const mdl::ModelRecord* m,unsigned b) const noexcept { return current(m,b); }
};
bool RegisterBoneKeyVmdTrial(mdl::ModelRecord*,mdl::BoneClipboardRecord&,int,VmdTailTrial&);
} // namespace mikudancestudio
