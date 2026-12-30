/* Marks the active dock icon without Plank's hard-edged box: the dot below the
 * icon rises a little when the app gets the focus and sinks again afterwards.
 * Build: gcc -O2 -fPIC -shared -o plank-dot.so plank-dot.c   (install.sh does this)
 * Use:   LD_PRELOAD=/path/plank-dot.so plank                  (bin/nicerice-dock)
 * The speed is ActiveTime (milliseconds) in the dock theme.                  */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
typedef struct { int x, y, w, h; } Rect;
typedef struct { double r, g, b, a; } Color;
typedef struct _cairo cairo_t;
typedef struct _pat cairo_pattern_t;
extern cairo_t *plank_surface_get_Context(void *);
extern void cairo_save(cairo_t *), cairo_restore(cairo_t *), cairo_fill(cairo_t *), cairo_new_path(cairo_t *);
extern void cairo_rectangle(cairo_t *, double, double, double, double);
extern void cairo_set_source(cairo_t *, cairo_pattern_t *);
extern cairo_pattern_t *cairo_pattern_create_radial(double, double, double, double, double, double);
extern void cairo_pattern_add_color_stop_rgba(cairo_pattern_t *, double, double, double, double, double);
extern void cairo_pattern_destroy(cairo_pattern_t *);

#define RISE 7.0   /* how far the dot rises, in pixels */

static void *item, *risen;             /* item being drawn, item whose dot is up */
static Color dot; static int dot_size, created;

/* Programs started from the dock must not inherit this */
__attribute__((constructor)) static void init(void) { unsetenv("LD_PRELOAD"); }

#define REAL(name) static __typeof__(&name) real; if (!real) real = (__typeof__(&name))dlsym(RTLD_NEXT, #name)

/* Plank asks for the state right before it draws the highlight */
int plank_dock_item_get_State(void *self) {
  REAL(plank_dock_item_get_State);
  item = self;
  return real(self);
}

/* Remember look of the normal dot. Plank creates it first, then the urgent one */
void *plank_dock_theme_create_indicator(void *self, int size, const Color *c, void *model) {
  REAL(plank_dock_theme_create_indicator);
  if (created++ % 2 == 0) { dot = *c; dot_size = size; }
  return real(self, size, c, model);
}

/* 0 = no dot. The risen dot replaces the normal one */
int plank_dock_item_get_Indicator(void *self) {
  REAL(plank_dock_item_get_Indicator);
  if (self && self == risen) { risen = NULL; return 0; }
  return real(self);
}

static void draw_dot(cairo_t *cr, double x, double y, double r) {
  static const double stop[][2] = {{0.1, 1}, {0.2, 0.6}, {0.25, 0.25}, {0.5, 0.15}, {1, 0}};
  cairo_pattern_t *p = cairo_pattern_create_radial(x, y, 0, x, y, r);
  cairo_pattern_add_color_stop_rgba(p, 0, 1, 1, 1, 1);
  for (int i = 0; i < 5; i++) cairo_pattern_add_color_stop_rgba(p, stop[i][0], dot.r, dot.g, dot.b, stop[i][1]);
  cairo_set_source(cr, p);
  cairo_rectangle(cr, x - r, y - r, 2 * r, 2 * r);
  cairo_fill(cr);
  cairo_pattern_destroy(p);
}

void plank_dock_theme_draw_active_glow(void *self, void *surface, const Rect *clip,
                                       const Rect *rect, const Color *c, double opacity, int pos) {
  (void)self; (void)clip; (void)c; (void)pos;   /* made for a dock at the bottom */
  risen = NULL;
  if (!surface || !item || !dot_size || opacity <= 0) return;
  int windows = plank_dock_item_get_Indicator(item);
  if (!windows) return;
  if (opacity > 1) opacity = 1;
  double t = opacity * opacity * (3 - 2 * opacity);        /* start and stop gently */
  double x = rect->x + rect->w / 2.0, y = rect->y + rect->h - dot_size / 24.0 - t * RISE;
  cairo_t *cr = plank_surface_get_Context(surface);
  cairo_save(cr);
  cairo_new_path(cr);
  if (windows == 1) draw_dot(cr, x, y, dot_size / 2.0);
  else { draw_dot(cr, x - 2, y, dot_size / 2.0); draw_dot(cr, x + 2, y, dot_size / 2.0); }
  cairo_restore(cr);
  risen = item;
}
