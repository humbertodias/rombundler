# Adapted from BennuGD64, zlib license. See ../docs/toolchain.LICENSE.
if (PLATFORM_DREAMCAST OR DREAMCAST)
  # GPF SDL tracks keys via key_states[]. KallistiOS before the key_state_t
  # union only has matrix[]. Current KOS has both fields; leave SDL alone then.
  set (_kbd "${sdl3_SOURCE_DIR}/src/video/dreamcast/SDL_dreamcastkeyboard.c")
  set (_kos_kbd "$ENV{KOS_BASE}/kernel/arch/dreamcast/include/dc/maple/keyboard.h")
  set (_kos_key_states FALSE)
  if (EXISTS "${_kos_kbd}")
    file (READ "${_kos_kbd}" _kos_kbd_txt)
    if (_kos_kbd_txt MATCHES "bool is_down")
      set (_kos_key_states TRUE)
    endif ()
  endif ()
  if (NOT _kos_key_states AND EXISTS "${_kbd}")
    file (READ "${_kbd}" _kbd_txt)
    if (_kbd_txt MATCHES "key_states\\[i\\]\\.was_down")
      string (REPLACE
        "bool was_down = state->key_states[i].was_down;\n        bool is_down = state->key_states[i].is_down;"
        "bool is_down = (state->matrix[i] == KEY_STATE_PRESSED);"
        _kbd_txt "${_kbd_txt}")
      file (WRITE "${_kbd}" "${_kbd_txt}")
    endif ()
  endif ()
  # CreateWindowFramebuffer only allocates sdl_dc_buf[] when DOUBLE_BUFFER is
  # set; UpdateWindowFramebuffer still defaults that hint to true and sq_cpy
  # from a NULL backbuffer (first frame visible, then VRAM wiped).
  set (_fb "${sdl3_SOURCE_DIR}/src/video/dreamcast/SDL_dreamcastframebuffer.c")
  if (EXISTS "${_fb}")
    file (READ "${_fb}" _fb_txt)
    if (_fb_txt MATCHES "if \\(double_buffer\\) \\{\n            sq_cpy\\(vram_l, sdl_dc_buf")
      string (REPLACE
        "if (double_buffer) {\n            sq_cpy(vram_l, sdl_dc_buf[sdl_dc_buf_index], h * pitch);"
        "if (double_buffer && sdl_dc_buf[sdl_dc_buf_index]) {\n            sq_cpy(vram_l, sdl_dc_buf[sdl_dc_buf_index], h * pitch);"
        _fb_txt "${_fb_txt}")
      file (WRITE "${_fb}" "${_fb_txt}")
    endif ()
  endif ()
endif ()

# The software frontend uses the PVR renderer. Avoid the older libGL port,
# which depends on direct-render entry points superseded by this KOS SDK.
set (_dc_video "${sdl3_SOURCE_DIR}/src/video/dreamcast/SDL_dreamcastvideo.c")
file (READ "${_dc_video}" _dc_video_source)
string (REGEX REPLACE "[^\n]*device->GL_[A-Za-z]+ = DREAMCAST_GL_[A-Za-z]+;\n"
  "" _dc_video_source "${_dc_video_source}")
file (WRITE "${_dc_video}" "${_dc_video_source}")
