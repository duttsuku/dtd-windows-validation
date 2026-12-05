#pragma once
#include <Windows.h>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <io.h>
#include "mikudancestudio/model.hpp"
#include "mikudancestudio/bone_key_layout.hpp"
#include "mikudancestudio/undo_layout.hpp"

namespace mikudancestudio::vmd_tiny {
enum class Tag : std::uint32_t { first=1, undo=2, redo=3, second=4 };

class State {
    const void* app_{};
    mdl::ModelRecord* model_{};
    const mdl::BoneRecord* bones_{};
    const mdl::BoneKey* keys_{};
    DWORD thread_{};
    wchar_t path_[1024]{};
    char nonce_[32]{};
    std::size_t path_len_{};
    std::int64_t hz_{};
    std::uint32_t first_cursor_{};
    std::uint32_t phase_{};
    bool dead_{}, linked_{}, fast_{}, busy_{};
    mdl::BoneKey before_[9]{}, first_[9]{};
    static bool env(const wchar_t* key, wchar_t* value, DWORD cap) noexcept {
        const auto n = GetEnvironmentVariableW(key, value, cap);
        return n != 0 && n < cap;
    }
    static bool read_time(std::int64_t& t) noexcept {
        LARGE_INTEGER q{};
        if (!QueryPerformanceCounter(&q) || q.QuadPart <= 0) return false;
        t = q.QuadPart;
        return true;
    }
    static bool file_info(HANDLE h, BY_HANDLE_FILE_INFORMATION& f) noexcept {
        return h != INVALID_HANDLE_VALUE && h && GetFileType(h) == FILE_TYPE_DISK &&
            GetFileInformationByHandle(h, &f) != FALSE &&
            !(f.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) &&
            (f.nFileIndexHigh != 0 || f.nFileIndexLow != 0);
    }
    static bool same_file(const BY_HANDLE_FILE_INFORMATION& a,
                          const BY_HANDLE_FILE_INFORMATION& b) noexcept {
        return a.dwVolumeSerialNumber == b.dwVolumeSerialNumber &&
            a.nFileIndexHigh == b.nFileIndexHigh && a.nFileIndexLow == b.nFileIndexLow &&
            a.nFileSizeHigh == b.nFileSizeHigh && a.nFileSizeLow == b.nFileSizeLow &&
            a.ftLastWriteTime.dwLowDateTime == b.ftLastWriteTime.dwLowDateTime &&
            a.ftLastWriteTime.dwHighDateTime == b.ftLastWriteTime.dwHighDateTime;
    }
    static bool emit(HANDLE h, const void* bytes, DWORD size) noexcept {
        DWORD wrote{};
        return size == 0 || (WriteFile(h, bytes, size, &wrote, nullptr) && wrote == size);
    }


#pragma pack(push,1)
    struct Head {
        char magic[8];
        char nonce[32];
        std::uint32_t pid,tid,tag,fast,admitted,hits,frame,undo_cursor,latest;
        std::uint32_t key_count, pre_count, snapshot_count;
        std::int64_t hz,qpc;
    };
#pragma pack(pop)
    static_assert(sizeof(Head)==104);
    static_assert(sizeof(mdl::BoneKey)==60 && sizeof(mdl::BoneKeyUndoEntry)==64);
    bool suffix(unsigned tag) noexcept {
        if (path_len_+2 >= 1024 || tag<1 || tag>4) return false;
        path_[path_len_]=L'.'; path_[path_len_+1]=static_cast<wchar_t>(L'0'+tag);
        path_[path_len_+2]=0;
        return true;
    }
    bool clean_file_path(const wchar_t* p) const noexcept {
        return p[0] && p[0]!=L'\\' && p[1]==L':' && p[2]==L'\\';
    }
    bool live(const void* a, mdl::ModelRecord* m) const noexcept {
        return !dead_ && linked_ && a==app_ && GetCurrentThreadId()==thread_ &&
               m && m==model_ && m->boneTable==bones_ && m->boneKeys==keys_ &&
               m->physicsMode==2 && m->boneCount==1;
    }
    static bool record_shape(const mdl::BoneKey* k,bool second) noexcept {
        constexpr unsigned slots[9]={0,1,3,2,4,5,7,6,8};
        constexpr unsigned frame[9]={0,39,42,45,48,102,105,108,111};
        constexpr float x[9]={0,.125f,.5f,-.75f,.875f,.125f,.5f,-.75f,.875f};
        const unsigned n=second?9u:5u;
        for (unsigned j=0;j<n;++j) {
            const auto& e=k[slots[j]];
            if (e.frame!=frame[j] || e.next!=(j+1<n?slots[j+1]:0u) ||
                e.previous!=(j?slots[j-1]:0u) || e.reserved[0] || e.reserved[1] ||
                (j && e.position[0]!=x[j])) return false;
        }
        for (unsigned j=n;j<9;++j)
            if (k[j].frame || k[j].next || k[j].previous || k[j].reserved[0] ||
                k[j].reserved[1]) return false;
        return true;
    }
    bool ceremony(Tag tag,unsigned frame,unsigned hit=0,bool admitted=false) noexcept {
        const unsigned t=static_cast<unsigned>(tag);
        std::int64_t q{};
        if (!suffix(t) || !read_time(q) || (model_->UndoCursor()>=mdl::kUndoHistoryDepth) ||
            (model_->LatestUndoCursor()>=mdl::kUndoHistoryDepth)) return false;
        auto& u=model_->undoRings[0].slots[model_->UndoCursor()];
        const unsigned snapshots=(tag==Tag::first || tag==Tag::second)?5u:0u;
        if (snapshots) {
            if (!u.keySnapshots || u.operation!=mdl::UndoOperation::BoneKeys ||
                u.recordCount!=5 || u.frame!=frame) return false;
            unsigned base=tag==Tag::first?0u:4u;
            for (unsigned i=0;i<5;++i)
                if (u.keySnapshots[i].index!=static_cast<int>(base+i) ||
                    u.keySnapshots[i].key.reserved[0] || u.keySnapshots[i].key.reserved[1]) return false;
        }
        Head h{{'D','T','D','V','T','N','0','1'},{},GetCurrentProcessId(),thread_,
               t,fast_?1u:0u,admitted?1u:0u,hit,frame,model_->UndoCursor(),
               model_->LatestUndoCursor(),9u,tag==Tag::first?9u:0u,snapshots,hz_,q};
        std::memcpy(h.nonce,nonce_,sizeof nonce_);
        HANDLE out=CreateFileW(path_,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if (out==INVALID_HANDLE_VALUE) return false;
        constexpr char seal[8]={'D','T','D','V','T','E','N','D'};
        const bool ready=emit(out,&h,sizeof h) && emit(out,keys_,sizeof before_) &&
            (!h.pre_count || emit(out,before_,sizeof before_)) &&
            (!snapshots || emit(out,u.keySnapshots,snapshots*sizeof(mdl::BoneKeyUndoEntry))) &&
            FlushFileBuffers(out) && emit(out,seal,sizeof seal);
        CloseHandle(out);
        if (ready) phase_=t;
        return ready;
    }

public:
    static State& get() noexcept { static thread_local State instance; return instance; }

    class Import {
        State& s_=State::get();
        HANDLE pin_{INVALID_HANDLE_VALUE};
        BY_HANDLE_FILE_INFORMATION original_{};
        int fd_{-1};
        unsigned frame_{};
        bool auth_{}, was_before_{};
        bool still_same() const noexcept {
            BY_HANDLE_FILE_INFORMATION a{},b{};
            const auto raw=_get_osfhandle(fd_);
            return raw!=-1 && raw!=-2 && file_info(pin_,a) &&
                file_info(reinterpret_cast<HANDLE>(raw),b) &&
                same_file(original_,a) && same_file(original_,b);
        }
    public:
        Import(const void* app,mdl::ModelRecord* m,int fd) noexcept : fd_(fd) {
            if (s_.busy_) { s_.dead_=true; return; }
            wchar_t enable[2]{}, path[1024]{}, nonce[33]{}, tail[2]{};
            if (!env(L"DTD_VMD_TINY_ENABLE",enable,2) || enable[0]!=L'1' ||
                !env(L"DTD_VMD_TINY_FIXTURE",path,1024) || !s_.clean_file_path(path)) return;
            if (s_.dead_ || (s_.phase_ && s_.phase_!=3)) { s_.dead_=true; return; }
            if (!m || !m->boneKeys || !m->boneTable || m->physicsMode!=2 ||
                m->boneCount!=1 || std::strcmp(m->boneTable[0].name,"Root")!=0) return;
            const auto raw=_get_osfhandle(fd);
            BY_HANDLE_FILE_INFORMATION actual{};
            if (raw==-1 || raw==-2 || !file_info(reinterpret_cast<HANDLE>(raw),actual)) return;
            pin_=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,
                              FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
            if (!file_info(pin_,original_) || !same_file(actual,original_) ||
                original_.nFileSizeHigh || original_.nFileSizeLow!=629u) return;
            if (!s_.linked_) {
                if (!env(L"DTD_VMD_TINY_NONCE",nonce,33) ||
                    !env(L"DTD_VMD_TINY_OUTPUT_BASE",s_.path_,1024) ||
                    !s_.clean_file_path(s_.path_)) return;
                bool any=false;
                for (unsigned i=0;i<32;++i) {
                    if (!((nonce[i]>=L'0' && nonce[i]<=L'9') ||
                          (nonce[i]>=L'a' && nonce[i]<=L'f'))) return;
                    s_.nonce_[i]=static_cast<char>(nonce[i]); any|=nonce[i]!=L'0';
                }
                if (!any) return;
                s_.path_len_=0;
                while (s_.path_[s_.path_len_]) ++s_.path_len_;
                for (unsigned i=1;i<=4;++i) {
                    if (!s_.suffix(i) || GetFileAttributesW(s_.path_)!=INVALID_FILE_ATTRIBUTES ||
                        GetLastError()!=ERROR_FILE_NOT_FOUND) return;
                }
                LARGE_INTEGER freq{};
                if (!QueryPerformanceFrequency(&freq) || freq.QuadPart<=0) return;
                s_.app_=app; s_.model_=m; s_.bones_=m->boneTable; s_.keys_=m->boneKeys;
                s_.thread_=GetCurrentThreadId(); s_.hz_=freq.QuadPart;
                s_.fast_=env(L"DTD_VMD_TAIL_HINT",tail,2) && tail[0]==L'1';
                s_.linked_=true;
            }
            if (!s_.live(app,m)) { s_.dead_=true; return; }
            auth_=s_.busy_=true;
        }
        ~Import() {
            if (pin_!=INVALID_HANDLE_VALUE) CloseHandle(pin_);
            if (auth_) s_.busy_=false;
        }
        Import(const Import&)=delete;
        Import& operator=(const Import&)=delete;
        void before(unsigned n,unsigned frame) noexcept {
            if (!auth_) return;
            frame_=frame;
            if (n!=5 || frame!=(s_.phase_==0?37u:100u)) { s_.dead_=true; return; }
            if (s_.phase_==0) {
                for (unsigned i=0;i<9;++i)
                    if (s_.keys_[i].frame || s_.keys_[i].next || s_.keys_[i].previous ||
                        s_.keys_[i].reserved[0] || s_.keys_[i].reserved[1]) { s_.dead_=true; return; }
                std::memcpy(s_.before_,s_.keys_,sizeof s_.before_);
            } else {
                for (unsigned i=0;i<5;++i) {
                    auto keep=s_.first_[i]; keep.allocated=0;
                    if (std::memcmp(&keep,s_.keys_+i,sizeof keep)!=0) { s_.dead_=true; return; }
                }
            }
            was_before_=true;
        }
        void after(bool success,unsigned frame,unsigned hits,bool admitted) noexcept {
            if (!auth_ || s_.dead_) return;
            const bool second=s_.phase_==3;
            if (!was_before_ || !success || frame!=frame_ || _telli64(fd_)!=609 ||
                !still_same() || !record_shape(s_.keys_,second) ||
                admitted!=(!second && s_.fast_) ||
                hits!=((!second && s_.fast_)?1u:0u)) { s_.dead_=true; return; }
            if (!second) {
                s_.first_cursor_=s_.model_->UndoCursor();
                std::memcpy(s_.first_,s_.keys_,sizeof s_.first_);
            } else {
                for (unsigned i=0;i<5;++i) {
                    auto keep=s_.first_[i]; keep.allocated=0; if(i==4)keep.next=5;
                    if (std::memcmp(&keep,s_.keys_+i,sizeof keep)!=0) { s_.dead_=true; return; }
                }
            }
            if (!s_.ceremony(second?Tag::second:Tag::first,frame,hits,admitted))
                s_.dead_=true;
        }
    };

    static void action(const void* a,mdl::ModelRecord* m,Tag tag,unsigned frame) noexcept {
        State& s=get();
        if (!s.linked_ || s.dead_) return;
        if (!s.live(a,m) || s.busy_ || frame!=37 || (tag==Tag::undo && s.phase_!=1) ||
            (tag==Tag::redo && s.phase_!=2) || (tag!=Tag::undo && tag!=Tag::redo)) {
            s.dead_=true; return;
        }
        const bool undo=tag==Tag::undo;
        const unsigned wanted_cursor=undo?(s.first_cursor_+mdl::kUndoHistoryDepth-1u)%mdl::kUndoHistoryDepth
                                         :s.first_cursor_;
        if (m->UndoCursor()!=wanted_cursor ||
            std::memcmp(s.keys_,undo?s.before_:s.first_,sizeof s.before_)!=0 ||
            !s.ceremony(tag,frame)) s.dead_=true;
    }
};
} // namespace mikudancestudio::vmd_tiny
