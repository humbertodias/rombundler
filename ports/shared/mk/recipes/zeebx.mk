ifeq ($(PORT_ZEEBX_SWITCH_SCRIPT),1)
CORE_PORT_COMMAND_zeebx := ./frontends/switch/compilar.sh --local
else
CORE_PORT_COMMAND_zeebx := cargo rustc --release -p zeebx-libretro --crate-type staticlib
endif
