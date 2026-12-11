CI_ARTIFACT := vita-arm

PORT_ALLOWED_CORES :=
PORT_EXCLUDED_CORES := HAMOOPI
PORT_CORE_RECIPES := zeebx

PORT_MAKE_PLATFORM := vita

CORE_CARGO_TARGET := armv7-sony-vita-newlibeabihf
CORE_CARGO_BUILD_STD := -Z build-std=std,panic_abort
CORE_CARGO_ENV := -e RUSTC_BOOTSTRAP=1 \
  -e CC_armv7_sony_vita_newlibeabihf=/usr/local/vitasdk/bin/arm-vita-eabi-gcc \
  -e CXX_armv7_sony_vita_newlibeabihf=/usr/local/vitasdk/bin/arm-vita-eabi-g++ \
  -e AR_armv7_sony_vita_newlibeabihf=/usr/local/vitasdk/bin/arm-vita-eabi-ar \
  -e CARGO_TARGET_ARMV7_SONY_VITA_NEWLIBEABIHF_LINKER=/usr/local/vitasdk/bin/arm-vita-eabi-gcc \
  -e 'CARGO_TARGET_ARMV7_SONY_VITA_NEWLIBEABIHF_RUSTFLAGS=-C link-self-contained=no -C panic=abort -C relocation-model=pic $(RUSTFLAGS)' \
  -e 'LIBSQLITE3_FLAGS=-DSQLITE_OMIT_WAL -DSQLITE_MAX_MMAP_SIZE=0 -DSQLITE_OMIT_LOAD_EXTENSION'
