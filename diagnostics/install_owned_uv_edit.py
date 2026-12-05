"""Build the optional cosmetic-free UI UV semantics hook after the exact loader overlay."""
import sys
from pathlib import Path
root=Path(sys.argv[1]);dest=root/'src/model/model_skinning.cpp'
h=Path(__file__).with_name('OwnedUvEdit.hpp')
o=dest.read_bytes();x=o.decode('utf-8')
nl='\r\n' if '\r\n' in x else '\n'
x=x.replace('\r\n','\n')
def edit(old,new):
    global x
    if x.count(old)!=1:raise SystemExit('expected exact baseline UV skinning anchor')
    x=x.replace(old,new)
edit('#include "mikudancestudio/ported_funcs.hpp"', '''#include "mikudancestudio/ported_funcs.hpp"
#ifdef DTD_VALIDATION_UV_EDIT_PROBE
#include "mikudancestudio/OwnedUvEdit.hpp"
#endif''')
edit('mdl::SkinnedVertex<AdditionalUvCount>& destination) {','''mdl::SkinnedVertex<AdditionalUvCount>& destination
#ifdef DTD_VALIDATION_UV_EDIT_PROBE
                          , unsigned observedIndex
#endif
                          ) {''')
edit('''        for (std::size_t component = 0; component < 4; ++component)
            destination.additionalUv[uv][component] = source.additionalUvByComponent[component][uv];''',
'''        for (std::size_t component = 0; component < 4; ++component) {
#ifdef DTD_VALIDATION_UV_EDIT_PROBE
            const float submitted=source.additionalUvByComponent[component][uv];
            dtd_uv_edit::store(observedIndex,uv,component,submitted);
            destination.additionalUv[uv][component]=submitted;
#else
            destination.additionalUv[uv][component] = source.additionalUvByComponent[component][uv];
#endif
        }''')
edit('        CopyPmxAdditionalUvs(source, main);','''#ifdef DTD_VALIDATION_UV_EDIT_PROBE
        if(i==0&&dtd_uv_edit::current) {
#ifdef _OPENMP
            dtd_uv_edit::current->workers=static_cast<unsigned>(omp_get_num_threads());
#else
#error Owned UV edit proof requires the pinned OpenMP-enabled x64 source.
#endif
        }
#endif
        CopyPmxAdditionalUvs(source, main
#ifdef DTD_VALIDATION_UV_EDIT_PROBE
                              , static_cast<unsigned>(i)
#endif
                              );''')
edit('    switch (additionalUv) {','''#ifdef DTD_VALIDATION_UV_EDIT_PROBE
    dtd_uv_edit::Capture uvEdit;
    uvEdit.begin(state,app->MainWindow(),app->CurrentFrame(),app->PlaybackActive()==0&&
        app->RecordingWindow()==nullptr&&app->FloatingWindow()==nullptr&&app->FullscreenMode()==0&&
        app->CameraMode()==0&&app->SelectedModelSlot()<kModelSlotCount&&app->SelectedModel()==model);
#endif
    switch (additionalUv) {''')
a='''    DumpModelVertexBuffers(app, model, mainVertices, edgeVertices, count, stride);
    DTD_TAPE_CALL("main_unlock", mainVb->Unlock());
    DTD_TAPE_CALL("edge_unlock", edgeVb->Unlock());'''
b='''    DumpModelVertexBuffers(app, model, mainVertices, edgeVertices, count, stride);
    mainVb->Unlock();
    edgeVb->Unlock();'''
pfx=a.splitlines()[0]
if x.count(a)==1:
    m='DTD_TAPE_CALL("main_unlock", mainVb->Unlock())'
    e='DTD_TAPE_CALL("edge_unlock", edgeVb->Unlock())'
    q=a
elif x.count(b)==1:
    m='mainVb->Unlock()';e='edgeVb->Unlock()';q=b
else:raise SystemExit('unsupported post-skin unlock anchors')
edit(q,pfx+'''
#ifdef DTD_VALIDATION_UV_EDIT_PROBE
    const HRESULT uvMainUnlock='''+m+''';
    const HRESULT uvEdgeUnlock='''+e+''';
    uvEdit.finish(uvMainUnlock,uvEdgeUnlock,app->CurrentFrame(),app->PlaybackActive()==0);
#else
'''+q.partition('\n')[2]+'''
#endif''')
out=root/'include/mikudancestudio/OwnedUvEdit.hpp'
if out.exists():raise SystemExit('existing UV edit observer')
data=h.read_bytes()
out.write_bytes(data)
dest.write_bytes(x.replace('\n',nl).encode('utf-8'))
