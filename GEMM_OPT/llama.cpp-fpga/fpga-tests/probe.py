# Direct ABI probe for a built GGML_BACKEND_DL module, without a model.
import ctypes as c
import os
import sys
from pathlib import Path

path=Path(sys.argv[1]).resolve()
if os.name=='nt':
    handles=[os.add_dll_directory(str(p)) for p in [path.parent,*map(Path,sys.argv[2:])]]
name=c.CFUNCTYPE(c.c_char_p,c.c_void_p)
count=c.CFUNCTYPE(c.c_size_t,c.c_void_p)
device=c.CFUNCTYPE(c.c_void_p,c.c_void_p,c.c_size_t)
class Reg(c.Structure):
    _fields_=[('api',c.c_int),('name',name),('count',count),('device',device)]
lib=c.CDLL(str(path))
lib.ggml_backend_init.restype=c.POINTER(Reg)
r=lib.ggml_backend_init()
assert r.contents.api==3 and r.contents.name(r)==b'FPGA'
assert r.contents.count(r)==0 and not r.contents.device(r,0)
print('PASS module ABI 3 zero devices')
