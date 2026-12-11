PORT_HAMOOPI_GENERATOR ?= Ninja

CORE_BUILD_COMMAND_hamoopi = cmake -S . -B build-core -G $(PORT_HAMOOPI_GENERATOR) -DCMAKE_BUILD_TYPE=Release -DHAMOOPI_LIBRETRO=ON $(PORT_HAMOOPI_TOOLCHAIN) && \
  cmake --build build-core --target hamoopi_libretro --parallel "$$(nproc)" && \
  cmake --install build-core --component HAMOOPI_Libretro --prefix build-core/libretro

CORE_PACKAGED_hamoopi := 1
define CORE_PUBLISH_hamoopi
package="$$work/build-core/libretro"; destination='$(patsubst %/cores,%,$(CORE_OUT))'; \
test -s "$$package/cores/hamoopi_libretro.a"; test -f "$$package/system/hamoopi/SETUP.lua"; \
rm -rf "$$destination"; mv "$$package" "$$destination"; \
result='$(CORE_OUT)/hamoopi_libretro.a'; \
source="$$result"
endef
