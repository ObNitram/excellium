#include "fractional_scale.h"

#include <dlfcn.h>
#include <epoxy/egl.h>
#include <gdk/gdkwayland.h>
#include <wayland-client.h>
#include <wayland-egl.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <mutex>

#include "fractional-scale-v1-client-protocol.h"
#include "viewporter-client-protocol.h"

// How it works
//
// On Wayland, Flutter presents its images in a surface of its own (a
// subsurface of the GTK window), at the integer scale of GTK. Two protocols
// make it possible to do better:
//
// - wp_fractional_scale_v1: the compositor reports the actual scale of the
//   screen, for example 1.5;
// - wp_viewport: the client tells which part of its image to display, and at
//   which size.
//
// The application receives the actual scale and draws at that scale, in the top
// left corner of the image Flutter believes it has to fill at the scale of GTK.
// For each presented image, this module asks the compositor to display only
// that part, over the whole window: it has exactly as many pixels as the window
// on screen, so nothing is resized.
//
// Flutter offers no access to its surface. The module gets hold of it by
// replacing three libwayland-egl functions that Flutter calls to create, resize
// and destroy it, and two EGL functions, through which Flutter presents it.
// This is the fragile point: if a version of Flutter goes about it differently,
// the module no longer sees any image, reports no scale, and the application
// keeps that of GTK.

namespace {

constexpr char kChannelName[] = "excellium/fractional_scale";

// Flutter rounds the size of its buffer to a multiple of the scale of GTK: the
// buffer may exceed the image by a few pixels.
constexpr int kMaxBufferPadding = 8;

using SwapBuffers = EGLBoolean (*)(EGLDisplay, EGLSurface);
using CreateWindowSurface = EGLSurface (*)(EGLDisplay,
                                           EGLConfig,
                                           EGLNativeWindowType,
                                           const EGLint*);

// True once everything required is there: both protocols and EGL.
bool g_active = false;
wp_viewporter* g_viewporter = nullptr;
wp_fractional_scale_manager_v1* g_scale_manager = nullptr;
SwapBuffers g_real_swap_buffers = nullptr;
CreateWindowSurface g_real_create_window_surface = nullptr;

// Main thread only, like the two scales below.
FlMethodChannel* g_channel = nullptr;
// Scale wanted by the compositor, in 120ths; 0 until it has said anything.
uint32_t g_preferred_scale = 0;
double g_announced_scale = 0;

struct Surface {
  wl_egl_window* window = nullptr;
  wl_surface* surface = nullptr;
  EGLSurface egl_surface = EGL_NO_SURFACE;
  wp_viewport* viewport = nullptr;
  wp_fractional_scale_v1* fractional_scale = nullptr;
  // Size requested for the next buffer, and size of the current one: a resize
  // only applies from the next buffer on.
  int window_width = 0;
  int window_height = 0;
  int buffer_width = 0;
  int buffer_height = 0;
  // True once an image has gone through this module.
  bool presented = false;
};

// What the application says about its images: their size in pixels, the scale
// of GTK for which Flutter planned them, and the scale at which the application
// actually draws them.
struct Frame {
  int width = 0;
  int height = 0;
  int window_scale = 0;
  double scale = 0;
};

// Flutter presents its images from another thread.
std::mutex g_mutex;
Surface g_surface;
Frame g_frame;

// The scale of the compositor, once it is certain that the images go through
// this module; 0 until then.
double announceable_scale() {
  std::lock_guard<std::mutex> lock(g_mutex);
  return g_surface.presented ? g_preferred_scale / 120.0 : 0;
}

void announce() {
  const double scale = announceable_scale();
  if (g_channel == nullptr || scale <= 0 || scale == g_announced_scale) {
    return;
  }
  g_announced_scale = scale;
  g_autoptr(FlValue) args = fl_value_new_float(scale);
  fl_method_channel_invoke_method(g_channel, "preferredScaleChanged", args,
                                  nullptr, nullptr, nullptr);
}

gboolean announce_when_idle(gpointer) {
  announce();
  return G_SOURCE_REMOVE;
}

void on_preferred_scale(void*, wp_fractional_scale_v1*, uint32_t scale) {
  g_preferred_scale = scale;
  announce();
}

const wp_fractional_scale_v1_listener kFractionalScaleListener = {
    on_preferred_scale,
};

void on_global(void*,
               wl_registry* registry,
               uint32_t name,
               const char* interface,
               uint32_t) {
  if (strcmp(interface, wp_viewporter_interface.name) == 0) {
    g_viewporter = static_cast<wp_viewporter*>(
        wl_registry_bind(registry, name, &wp_viewporter_interface, 1));
  } else if (strcmp(interface, wp_fractional_scale_manager_v1_interface.name) ==
             0) {
    g_scale_manager = static_cast<wp_fractional_scale_manager_v1*>(
        wl_registry_bind(registry, name,
                         &wp_fractional_scale_manager_v1_interface, 1));
  }
}

void on_global_remove(void*, wl_registry*, uint32_t) {}

const wl_registry_listener kRegistryListener = {on_global, on_global_remove};

// The answer of the compositor is awaited on a separate event queue, so as not
// to process the events of GTK here.
void bind_globals(wl_display* display) {
  wl_event_queue* queue = wl_display_create_queue(display);
  wl_display* wrapper =
      static_cast<wl_display*>(wl_proxy_create_wrapper(display));
  wl_proxy_set_queue(reinterpret_cast<wl_proxy*>(wrapper), queue);
  wl_registry* registry = wl_display_get_registry(wrapper);
  wl_proxy_wrapper_destroy(wrapper);

  wl_registry_add_listener(registry, &kRegistryListener, nullptr);
  wl_display_roundtrip_queue(display, queue);

  // The events of the protocols, however, must be processed with those of GTK.
  if (g_viewporter != nullptr) {
    wl_proxy_set_queue(reinterpret_cast<wl_proxy*>(g_viewporter), nullptr);
  }
  if (g_scale_manager != nullptr) {
    wl_proxy_set_queue(reinterpret_cast<wl_proxy*>(g_scale_manager), nullptr);
  }
  wl_registry_destroy(registry);
  wl_event_queue_destroy(queue);
}

bool called_by_flutter(void* return_address) {
  Dl_info info;
  return dladdr(return_address, &info) != 0 && info.dli_fname != nullptr &&
         strstr(info.dli_fname, "libflutter_linux_gtk") != nullptr;
}

// Must be called right before presenting the buffer, with [g_mutex] held.
void apply_viewport_locked() {
  const Surface& s = g_surface;
  if (s.viewport == nullptr || g_frame.scale <= 0 || g_frame.window_scale < 1 ||
      s.buffer_width < 1 || s.buffer_height < 1) {
    return;
  }
  // The size of the image in the buffer: the one given by the application if it
  // is about this very buffer, otherwise the whole buffer (an image from before
  // a resize).
  auto frame_side = [](int buffer, int frame) {
    return buffer >= frame && buffer - frame < kMaxBufferPadding ? frame
                                                                 : buffer;
  };
  const int frame_width = frame_side(s.buffer_width, g_frame.width);
  const int frame_height = frame_side(s.buffer_height, g_frame.height);
  // The window, in GTK points.
  const int width = std::max(1, frame_width / g_frame.window_scale);
  const int height = std::max(1, frame_height / g_frame.window_scale);
  // What the application drew there, in pixels: the window at the actual scale.
  // Must round in the same way as fractional_scale.dart.
  auto visible_side = [](int points, int buffer) {
    const long pixels = lround(points * g_frame.scale);
    return static_cast<int>(std::min<long>(std::max<long>(pixels, 1), buffer));
  };
  const int visible_width = visible_side(width, s.buffer_width);
  const int visible_height = visible_side(height, s.buffer_height);

  // The buffer is described in pixels: its scale is set back to 1, and the
  // display size takes its place. Flutter only sets the scale of the buffer
  // when the surface is created, and leaves it wrong when the window changes
  // screen.
  wl_surface_set_buffer_scale(s.surface, 1);
  wp_viewport_set_source(s.viewport, 0, 0, wl_fixed_from_int(visible_width),
                         wl_fixed_from_int(visible_height));
  wp_viewport_set_destination(s.viewport, width, height);
}

EGLBoolean swap_buffers(EGLDisplay display, EGLSurface egl_surface) {
  bool ours;
  {
    std::lock_guard<std::mutex> lock(g_mutex);
    ours = egl_surface != EGL_NO_SURFACE &&
           egl_surface == g_surface.egl_surface;
    if (ours) {
      apply_viewport_locked();
    }
  }

  const EGLBoolean result = g_real_swap_buffers(display, egl_surface);

  if (ours) {
    bool first;
    {
      std::lock_guard<std::mutex> lock(g_mutex);
      g_surface.buffer_width = g_surface.window_width;
      g_surface.buffer_height = g_surface.window_height;
      first = !g_surface.presented;
      g_surface.presented = true;
    }
    if (first) {
      // Images do go through here: the application can be told.
      g_idle_add(announce_when_idle, nullptr);
    }
  }
  return result;
}

EGLSurface create_window_surface(EGLDisplay display,
                                 EGLConfig config,
                                 EGLNativeWindowType window,
                                 const EGLint* attributes) {
  const EGLSurface egl_surface =
      g_real_create_window_surface(display, config, window, attributes);
  std::lock_guard<std::mutex> lock(g_mutex);
  if (g_surface.window != nullptr &&
      reinterpret_cast<wl_egl_window*>(window) == g_surface.window) {
    g_surface.egl_surface = egl_surface;
  }
  return egl_surface;
}

void on_method_call(FlMethodChannel*, FlMethodCall* call, gpointer) {
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (strcmp(method, "preferredScale") == 0) {
    g_announced_scale = announceable_scale();
    g_autoptr(FlValue) result = fl_value_new_float(g_announced_scale);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (strcmp(method, "setFrame") == 0 &&
             fl_value_get_type(args) == FL_VALUE_TYPE_LIST &&
             fl_value_get_length(args) == 4 &&
             fl_value_get_type(fl_value_get_list_value(args, 0)) ==
                 FL_VALUE_TYPE_INT &&
             fl_value_get_type(fl_value_get_list_value(args, 1)) ==
                 FL_VALUE_TYPE_INT &&
             fl_value_get_type(fl_value_get_list_value(args, 2)) ==
                 FL_VALUE_TYPE_INT &&
             fl_value_get_type(fl_value_get_list_value(args, 3)) ==
                 FL_VALUE_TYPE_FLOAT) {
    Frame frame;
    frame.width = fl_value_get_int(fl_value_get_list_value(args, 0));
    frame.height = fl_value_get_int(fl_value_get_list_value(args, 1));
    frame.window_scale = fl_value_get_int(fl_value_get_list_value(args, 2));
    frame.scale = fl_value_get_float(fl_value_get_list_value(args, 3));
    {
      std::lock_guard<std::mutex> lock(g_mutex);
      g_frame = frame;
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

}  // namespace

// The three replaced libwayland-egl functions. Being defined here, in the
// program, they come before those of the library for the whole process; only
// the calls from Flutter are tracked.
extern "C" {

__attribute__((visibility("default"))) wl_egl_window* wl_egl_window_create(
    wl_surface* surface,
    int width,
    int height) {
  static const auto real =
      reinterpret_cast<wl_egl_window* (*)(wl_surface*, int, int)>(
          dlsym(RTLD_NEXT, "wl_egl_window_create"));
  if (real == nullptr) {
    return nullptr;
  }
  wl_egl_window* window = real(surface, width, height);
  if (window == nullptr || !g_active ||
      !called_by_flutter(__builtin_return_address(0))) {
    return window;
  }

  std::lock_guard<std::mutex> lock(g_mutex);
  // A single view, hence a single surface at a time.
  if (g_surface.window == nullptr) {
    g_surface = Surface();
    g_surface.window = window;
    g_surface.surface = surface;
    g_surface.window_width = g_surface.buffer_width = width;
    g_surface.window_height = g_surface.buffer_height = height;
    g_surface.viewport = wp_viewporter_get_viewport(g_viewporter, surface);
    g_surface.fractional_scale =
        wp_fractional_scale_manager_v1_get_fractional_scale(g_scale_manager,
                                                            surface);
    wp_fractional_scale_v1_add_listener(g_surface.fractional_scale,
                                        &kFractionalScaleListener, nullptr);
  }
  return window;
}

__attribute__((visibility("default"))) void wl_egl_window_resize(
    wl_egl_window* window,
    int width,
    int height,
    int dx,
    int dy) {
  static const auto real =
      reinterpret_cast<void (*)(wl_egl_window*, int, int, int, int)>(
          dlsym(RTLD_NEXT, "wl_egl_window_resize"));
  if (real != nullptr) {
    real(window, width, height, dx, dy);
  }
  std::lock_guard<std::mutex> lock(g_mutex);
  if (window != nullptr && window == g_surface.window) {
    g_surface.window_width = width;
    g_surface.window_height = height;
  }
}

__attribute__((visibility("default"))) void wl_egl_window_destroy(
    wl_egl_window* window) {
  static const auto real = reinterpret_cast<void (*)(wl_egl_window*)>(
      dlsym(RTLD_NEXT, "wl_egl_window_destroy"));
  {
    std::lock_guard<std::mutex> lock(g_mutex);
    if (window != nullptr && window == g_surface.window) {
      wp_fractional_scale_v1_destroy(g_surface.fractional_scale);
      wp_viewport_destroy(g_surface.viewport);
      g_surface = Surface();
    }
  }
  if (real != nullptr) {
    real(window);
  }
}

}  // extern "C"

void fractional_scale_init(GdkDisplay* display) {
  if (g_strcmp0(g_getenv("EXCELLIUM_FRACTIONAL_SCALE"), "0") == 0 ||
      !GDK_IS_WAYLAND_DISPLAY(display)) {
    return;
  }
  bind_globals(gdk_wayland_display_get_wl_display(display));
  if (g_viewporter == nullptr || g_scale_manager == nullptr) {
    return;
  }

  // The real EGL functions, which Flutter calls through libepoxy.
  void* egl = dlopen("libEGL.so.1", RTLD_LAZY);
  if (egl == nullptr) {
    return;
  }
  g_real_swap_buffers =
      reinterpret_cast<SwapBuffers>(dlsym(egl, "eglSwapBuffers"));
  g_real_create_window_surface = reinterpret_cast<CreateWindowSurface>(
      dlsym(egl, "eglCreateWindowSurface"));
  if (g_real_swap_buffers == nullptr ||
      g_real_create_window_surface == nullptr) {
    return;
  }
  epoxy_eglSwapBuffers = swap_buffers;
  epoxy_eglCreateWindowSurface = create_window_surface;
  g_active = true;
}

void fractional_scale_attach(FlView* view) {
  if (!g_active || g_channel != nullptr) {
    return;
  }
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), kChannelName,
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(g_channel, on_method_call, nullptr,
                                            nullptr);
}
