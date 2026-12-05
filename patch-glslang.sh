function patch_glslang() {
  perl -0pi -e 's/THREAD_LOCAL TPoolAllocator defaultAllocator;\n    return &defaultAllocator;/THREAD_LOCAL TPoolAllocator* defaultAllocator = nullptr;\n    if (!defaultAllocator)\n        defaultAllocator = new TPoolAllocator;\n    return defaultAllocator;/' glslang/MachineIndependent/PoolAlloc.cpp
}
