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

// Comment ça marche
//
// Sous Wayland, Flutter présente ses images dans une surface à lui (une
// sous-surface de la fenêtre GTK), à l'échelle entière de GTK. Deux protocoles
// permettent de faire mieux :
//
// - wp_fractional_scale_v1 : le compositeur annonce l'échelle réelle de
//   l'écran, par exemple 1,5 ;
// - wp_viewport : le client dit quelle partie de son image afficher, et dans
//   quelle taille.
//
// L'application reçoit l'échelle réelle et dessine à cette échelle, dans le
// coin haut gauche de l'image que Flutter croit devoir remplir à l'échelle de
// GTK. À chaque image présentée, ce module demande au compositeur de n'en
// afficher que cette partie, sur toute la fenêtre : elle a exactement le
// nombre de pixels de la fenêtre à l'écran, donc rien n'est redimensionné.
//
// Flutter n'offre aucun accès à sa surface. Le module s'en saisit en
// remplaçant trois fonctions de libwayland-egl que Flutter appelle pour la
// créer, la redimensionner et la détruire, et deux fonctions d'EGL, par
// lesquelles il la présente. C'est le point fragile : si une version de
// Flutter s'y prend autrement, le module ne voit plus passer d'image,
// n'annonce aucune échelle, et l'application garde celle de GTK.

namespace {

constexpr char kChannelName[] = "excellium/fractional_scale";

// Flutter arrondit la taille de son tampon à un multiple de l'échelle de GTK :
// le tampon peut dépasser l'image de quelques pixels.
constexpr int kMaxBufferPadding = 8;

using SwapBuffers = EGLBoolean (*)(EGLDisplay, EGLSurface);
using CreateWindowSurface = EGLSurface (*)(EGLDisplay,
                                           EGLConfig,
                                           EGLNativeWindowType,
                                           const EGLint*);

// Vrai quand tout ce qu'il faut est là : les deux protocoles et EGL.
bool g_active = false;
wp_viewporter* g_viewporter = nullptr;
wp_fractional_scale_manager_v1* g_scale_manager = nullptr;
SwapBuffers g_real_swap_buffers = nullptr;
CreateWindowSurface g_real_create_window_surface = nullptr;

// Fil principal seulement.
FlMethodChannel* g_channel = nullptr;
// Échelle voulue par le compositeur, en 120es ; 0 tant qu'il n'a rien dit.
uint32_t g_preferred_scale = 0;
// Dernière échelle transmise à l'application.
double g_announced_scale = 0;

// La surface dans laquelle Flutter présente ses images.
struct Surface {
  wl_egl_window* window = nullptr;
  wl_surface* surface = nullptr;
  EGLSurface egl_surface = EGL_NO_SURFACE;
  wp_viewport* viewport = nullptr;
  wp_fractional_scale_v1* fractional_scale = nullptr;
  // Taille demandée pour le prochain tampon, et taille du tampon en cours :
  // un redimensionnement ne vaut qu'à partir du tampon suivant.
  int window_width = 0;
  int window_height = 0;
  int buffer_width = 0;
  int buffer_height = 0;
  // Vrai dès qu'une image est passée par ce module.
  bool presented = false;
};

// Ce que l'application dit de ses images : leur taille en pixels, l'échelle
// de GTK pour laquelle Flutter les a prévues, et l'échelle à laquelle elle
// les dessine vraiment.
struct Frame {
  int width = 0;
  int height = 0;
  int window_scale = 0;
  double scale = 0;
};

// Flutter présente ses images depuis un autre fil.
std::mutex g_mutex;
Surface g_surface;
Frame g_frame;

// Échelle à transmettre à l'application : celle du compositeur, une fois sûr
// que les images passent bien par ce module.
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

// Cherche les deux protocoles auprès du compositeur. La réponse est attendue
// sur une file d'événements à part, pour ne pas traiter ici ceux de GTK.
void bind_globals(wl_display* display) {
  wl_event_queue* queue = wl_display_create_queue(display);
  wl_display* wrapper =
      static_cast<wl_display*>(wl_proxy_create_wrapper(display));
  wl_proxy_set_queue(reinterpret_cast<wl_proxy*>(wrapper), queue);
  wl_registry* registry = wl_display_get_registry(wrapper);
  wl_proxy_wrapper_destroy(wrapper);

  wl_registry_add_listener(registry, &kRegistryListener, nullptr);
  wl_display_roundtrip_queue(display, queue);

  // Leurs événements, eux, sont à traiter avec ceux de GTK.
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

// Dit au compositeur quelle partie du tampon afficher, et dans quelle taille.
// À appeler juste avant de présenter le tampon, [g_mutex] pris.
void apply_viewport_locked() {
  const Surface& s = g_surface;
  if (s.viewport == nullptr || g_frame.scale <= 0 || g_frame.window_scale < 1 ||
      s.buffer_width < 1 || s.buffer_height < 1) {
    return;
  }
  // La taille de l'image dans le tampon : celle que l'application a donnée si
  // c'est bien ce tampon-là, sinon tout le tampon (une image d'avant un
  // redimensionnement).
  auto frame_side = [](int buffer, int frame) {
    return buffer >= frame && buffer - frame < kMaxBufferPadding ? frame
                                                                 : buffer;
  };
  const int frame_width = frame_side(s.buffer_width, g_frame.width);
  const int frame_height = frame_side(s.buffer_height, g_frame.height);
  // La fenêtre, en points de GTK.
  const int width = std::max(1, frame_width / g_frame.window_scale);
  const int height = std::max(1, frame_height / g_frame.window_scale);
  // Ce que l'application y a dessiné, en pixels : la fenêtre à l'échelle
  // réelle. Même arrondi que dans fractional_scale.dart.
  auto visible_side = [](int points, int buffer) {
    const long pixels = lround(points * g_frame.scale);
    return static_cast<int>(std::min<long>(std::max<long>(pixels, 1), buffer));
  };
  const int visible_width = visible_side(width, s.buffer_width);
  const int visible_height = visible_side(height, s.buffer_height);

  // Le tampon est décrit en pixels : son échelle est remise à 1, et c'est la
  // taille d'affichage qui la remplace. Flutter, lui, ne règle l'échelle du
  // tampon qu'à la création de la surface, et la laisse fausse quand la
  // fenêtre change d'écran.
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
      // Les images passent bien par ici : l'application peut être prévenue.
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

// Les trois fonctions de libwayland-egl remplacées. Définies ici, dans le
// programme, elles passent avant celles de la bibliothèque pour tout le
// processus ; seuls les appels de Flutter sont suivis.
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
  // Une seule vue, donc une seule surface à la fois.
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

  // Les vraies fonctions d'EGL, que Flutter appelle à travers libepoxy.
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
