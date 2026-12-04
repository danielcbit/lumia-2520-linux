#!/usr/bin/env python3
"""Offline checks: real PE layout, relocation, reference entry ABI.
Does not emulate the tablet MMU: context switch is intercepted explicitly.
"""
import re,sys
import pefile
from unicorn import Uc,UC_ARCH_ARM,UC_MODE_THUMB,UC_HOOK_CODE
from unicorn.arm_const import *
p=pefile.PE(sys.argv[1]); text=open(sys.argv[2]).read()
def sym(n):
 m=re.search(r'\s'+re.escape(n)+r'\s+([0-9a-fA-F]{8,16})\s',text)
 assert m,n
 return int(m[1],16)
assert p.FILE_HEADER.Machine==0x1c4
assert p.OPTIONAL_HEADER.Subsystem==16
assert p.OPTIONAL_HEADER.FileAlignment==512
assert p.OPTIONAL_HEADER.AddressOfEntryPoint&1
assert not [w for w in p.get_warnings() if not w.startswith('Byte 0x00 makes up')],p.get_warnings()
for block in p.DIRECTORY_ENTRY_BASERELOC:
 for e in block.entries:
  assert e.type in (0,3,7),e.type
  if e.type: assert e.rva>=p.OPTIONAL_HEADER.SizeOfHeaders
# Exercise native Thumb BlApplicationEntry with a synthetic parameter block.
# Only CP15/MMU and actual EFI payload boundaries are mocked, not entry code.
u=Uc(UC_ARCH_ARM,UC_MODE_THUMB)
base=p.OPTIONAL_HEADER.ImageBase
u.mem_map(base,0x10000);u.mem_write(base,p.get_memory_mapped_image())
u.mem_map(0x10000000,0x10000)
params=0x10001000;fd=params+0x100;sp=0x10008000;ret=base+0xf000
import struct
u.mem_write(params+0x30,struct.pack('<I',0x100))
u.mem_write(fd+8,struct.pack('<II',0x12345678,0x23456780))
u.reg_write(UC_ARM_REG_SP,sp);u.reg_write(UC_ARM_REG_R0,params)
u.reg_write(UC_ARM_REG_R1,0);u.reg_write(UC_ARM_REG_LR,ret|1)
seen=[]
def hook(u,addr,size,data):
 if addr==(sym('SwitchToRealModeContext')&~1):
  assert u.reg_read(UC_ARM_REG_R0)==fd
  seen.append('context');u.reg_write(UC_ARM_REG_PC,u.reg_read(UC_ARM_REG_LR))
 elif addr==(sym('EFIApp_Main')&~1):
  assert u.reg_read(UC_ARM_REG_R0)==0x12345678
  assert u.reg_read(UC_ARM_REG_R1)==0x23456780
  assert u.reg_read(UC_ARM_REG_R2)==params
  seen.append('payload');u.emu_stop()
u.hook_add(UC_HOOK_CODE,hook)
u.emu_start(base+p.OPTIONAL_HEADER.AddressOfEntryPoint,ret,count=1000)
assert seen==['context','payload'],seen
print('PASS: PE layout and relocation types; reference entry reaches context then payload with correct r0/r1/r2')
